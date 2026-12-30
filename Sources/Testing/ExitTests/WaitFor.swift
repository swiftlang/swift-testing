//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024–2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if !SWT_NO_PROCESS_SPAWNING
internal import _TestingInternals

#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD)
/// Block the calling thread, wait for the target process to exit, and return
/// a value describing the conditions under which it exited.
///
/// - Parameters:
///   - pid: The ID of the process to wait for.
///
/// - Throws: If the exit status of the process with ID `pid` cannot be
///   determined (i.e. it does not represent an exit condition.)
private func _blockAndWait(for pid: consuming pid_t) throws(any Error) -> ExitStatus {
  let pid = consume pid

  // Get the exit status of the process or throw an error (other than EINTR.)
  while true {
    var siginfo = unsafe siginfo_t()
    if unsafe 0 == waitid(P_PID, id_t(pid), &siginfo, WEXITED) {
      switch unsafe siginfo.si_code {
      case .init(CLD_EXITED):
        return .exitCode(unsafe siginfo.si_status)
      case .init(CLD_KILLED), .init(CLD_DUMPED):
        return .signal(unsafe siginfo.si_status)
      default:
        throw SystemError(description: "Unexpected siginfo_t value. \(fileABugMessage(context: unsafe String(reflecting: siginfo)))")
      }
    } else if case let errorCode = swt_errno(), errorCode != EINTR {
      throw CError(rawValue: errorCode)
    }
  }
}
#endif

#if os(anyAppleOS) && !SWT_NO_LIBDISPATCH
/// Asynchronously wait for a process to terminate using a dispatch source.
///
/// - Parameters:
///   - processID: The ID of the process to wait for.
///
/// - Returns: The exit condition of `processID`.
///
/// - Throws: If the exit status of the process with ID `processID` cannot be
///   determined (i.e. it does not represent an exit condition.)
///
/// This implementation of `wait(for:)` suspends the calling task until
/// libdispatch reports that `processID` has terminated, then synchronously
/// calls `_blockAndWait(for:)` (which should not block because `processID` will
/// have already terminated by that point.)
///
/// - Note: The open-source implementation of libdispatch available on Linux
///   and other platforms does not support `DispatchSourceProcess`. Those
///   platforms use an alternate implementation below.
nonisolated(nonsending) func wait(for processID: consuming ProcessID) async throws(any Error) -> ExitStatus {
  let pid = (consume processID).rawValue

  let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit)
  defer {
    source.cancel()
  }
  await withCheckedContinuation { continuation in
    source.setEventHandler {
      continuation.resume()
    }
    source.resume()
  }
  withExtendedLifetime(source) {}

  return try _blockAndWait(for: pid)
}
#elseif os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD)
/// A mapping of awaited child PIDs to their corresponding Swift continuations.
///
/// - Note: `pthread_mutex_t` is not consistently `unsafe` on all platforms.
private nonisolated(unsafe) let _childProcessContinuations = {
  @diagnose(StrictMemorySafety, as: ignored)
  let result = ManagedBuffer<[pid_t: CheckedContinuation<ExitStatus, any Error>], pthread_mutex_t>.create(
    minimumCapacity: 1,
    makingHeaderWith: { _ in [:] }
  )

  unsafe result.withUnsafeMutablePointers { _, lock in
    _ = unsafe pthread_mutex_init(lock, nil)
  }

  return unsafe __requiringUnsafe(result)
}()

/// Access the value in `_childProcessContinuations` while guarded by its lock.
///
/// - Parameters:
///   - body: A closure to invoke while the lock is held.
///
/// - Returns: Whatever is returned by `body`.
///
/// - Throws: Whatever is thrown by `body`.
///
/// @Comment {
///   This function is considered memory-safe because its implementation
///   performs no unsafe operations of its own, though it calls through to
///   `body` which may or may not be safe.
/// }
@safe private func _withLockedChildProcessContinuations<R, E>(
  _ body: (
    _ childProcessContinuations: inout [pid_t: CheckedContinuation<ExitStatus, any Error>],
    _ lock: UnsafeMutablePointer<pthread_mutex_t>
  ) throws(E) -> R
) throws(E) -> R {
  unsafe try _childProcessContinuations.withUnsafeMutablePointers { childProcessContinuations, lock throws(E) in
    _ = unsafe pthread_mutex_lock(lock)
    defer {
      _ = unsafe pthread_mutex_unlock(lock)
    }

    return unsafe try body(&childProcessContinuations.pointee, lock)
  }
}

/// A condition variable used to suspend the waiter thread created by
/// `_createWaitThread()` when there are no child processes to await.
private nonisolated(unsafe) let _waitThreadNoChildrenCondition = {
  let result = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)
  _ = unsafe pthread_cond_init(result, nil)
  return unsafe result
}()

#if os(Linux) && !SWT_NO_DYNAMIC_LINKING
/// Set the name of the current thread.
///
/// This function declaration is provided because `pthread_setname_np()` is
/// only declared if `_GNU_SOURCE` is set, but setting it causes build errors
/// due to conflicts with Swift's Glibc module.
private let _pthread_setname_np = unsafe symbol(named: "pthread_setname_np").map {
  unsafe castCFunction(at: $0, to: (@convention(c) (pthread_t, UnsafePointer<CChar>) -> CInt).self)
}
#endif

/// Create a waiter thread that is responsible for waiting for child processes
/// to exit.
private let _createWaitThread: Void = {
  // The body of the thread's run loop.
  func waitForAnyChild() {
    // Listen for child process exit events. WNOWAIT means we don't perturb the
    // state of a terminated (zombie) child process, allowing us to fetch the
    // continuation (if available) before reaping.
    var siginfo = unsafe siginfo_t()
    if unsafe 0 == waitid(P_ALL, 0, &siginfo, WEXITED | WNOWAIT) {
      if case let pid = unsafe siginfo.si_pid, pid != 0 {
        let continuation = _withLockedChildProcessContinuations { childProcessContinuations, _ in
          childProcessContinuations.removeValue(forKey: pid)
        }

        // If we had a continuation for this PID, allow the process to be reaped
        // and pass the resulting exit condition back to the calling task. If
        // there is no continuation, then either it hasn't been stored yet or
        // this child process is not tracked by the waiter thread.
        if let continuation {
          let result = Result {
            try _blockAndWait(for: pid)
          }
          continuation.resume(with: result)
        }
      }
    } else if case let errorCode = swt_errno(), errorCode == ECHILD {
      // We got ECHILD. If there are no continuations added right now, we should
      // suspend this thread on the no-children condition until it's awoken by a
      // newly-scheduled waiter process. (If this condition is spuriously
      // woken, we'll just loop again, which is fine.) Note that we read errno
      // outside the lock in case acquiring the lock perturbs it.
      _withLockedChildProcessContinuations { childProcessContinuations, lock in
        if childProcessContinuations.isEmpty {
          _ = unsafe pthread_cond_wait(_waitThreadNoChildrenCondition, lock)
        }
      }
    }
  }

  // Create the thread. It will run immediately; because it runs in an infinite
  // loop, we aren't worried about detaching or joining it.
#if os(anyAppleOS) || os(FreeBSD) || os(OpenBSD)
  var thread: pthread_t?
#else
  var thread = pthread_t()
#endif
  _ = unsafe pthread_create(
    &thread,
    nil,
    { _ in
      // Set the thread name to help with diagnostics. Note that different
      // platforms support different thread name lengths. See MAXTHREADNAMESIZE
      // on Darwin, TASK_COMM_LEN on Linux, MAXCOMLEN on FreeBSD, and _MAXCOMLEN
      // on OpenBSD. We try to maximize legibility in the available space.
#if os(anyAppleOS)
      _ = unsafe pthread_setname_np("Swift Testing subprocess monitor")
#elseif os(Linux)
#if !SWT_NO_DYNAMIC_LINKING
      _ = unsafe _pthread_setname_np?(pthread_self(), "SWT prc monitor")
#endif
#elseif os(FreeBSD)
      unsafe pthread_set_name_np(pthread_self(), "SWT subproc monitor")
#elseif os(OpenBSD)
      unsafe pthread_set_name_np(pthread_self(), "SWT subprocess monitor")
#else
#warning("Platform-specific implementation missing: thread naming unavailable")
#endif

      // Run an infinite loop that waits for child processes to terminate and
      // captures their exit statuses.
      while true {
        waitForAnyChild()
      }
    },
    nil
  )
}()

/// Asynchronously wait for a process to terminate using a background thread
/// that calls `waitid()` in a loop.
///
/// - Parameters:
///   - processID: The ID of the process to wait for.
///
/// - Returns: The exit condition of `processID`.
///
/// - Throws: If the exit status of the process with ID `processID` cannot be
///   determined (i.e. it does not represent an exit condition.)
///
/// This implementation of `wait(for:)` suspends the calling task until
/// `waitid()`, called on a shared background thread, reports that `processID`
/// has terminated, then calls `_blockAndWait(for:)` (which should not block
/// because `processID` will have already terminated by that point.)
///
/// On Apple platforms, the libdispatch-based implementation above is more
/// efficient because it does not need to permanently reserve a thread.
nonisolated(nonsending) func wait(for processID: consuming ProcessID) async throws(any Error) -> ExitStatus {
  let pid = (consume processID).rawValue

  // Ensure the waiter thread is running.
  _createWaitThread

  return try await withCheckedThrowingContinuation { continuation in
    _withLockedChildProcessContinuations { childProcessContinuations, _ in
      // We don't need to worry about a race condition here because waitid()
      // does not clear the wait/zombie state of the child process. If it sees
      // the child process has terminated and manages to acquire the lock before
      // we add this continuation to the dictionary, then it will simply loop
      // and report the status again.
      let oldContinuation = childProcessContinuations.updateValue(continuation, forKey: pid)
      assert(oldContinuation == nil, "Unexpected continuation found for PID \(pid). \(fileABugMessage)")

      // Wake up the waiter thread if it is waiting for more child processes.
      _ = unsafe pthread_cond_signal(_waitThreadNoChildrenCondition)
    }
  }
}
#elseif os(Windows)
/// Asynchronously wait for a process to terminate using the Windows thread
/// pool.
///
/// - Parameters:
///   - processID: A value representing the process to wait for. This handle is
///   	closed before the function returns.
///
/// - Returns: The exit condition of `processID`.
///
/// - Throws: Any error encountered calling `RegisterWaitForSingleObject()` or
///   `GetExitCodeProcess()`.
///
/// This implementation of `wait(for:)` calls `RegisterWaitForSingleObject()` to
/// wait for `processID`, suspends the calling task until the waiter's callback
/// is called, then calls `GetExitCodeProcess()`.
nonisolated(nonsending) func wait(for processID: consuming ProcessID) async throws(any Error) -> ExitStatus {
  let processHandle = unsafe (consume processID).rawValue
  defer {
    _ = unsafe CloseHandle(processHandle)
  }

  // Once the continuation resumes, it will need to unregister the wait, so
  // yield the wait handle back to the calling scope.
  var waitHandle: HANDLE?
  defer {
    if let waitHandle = unsafe waitHandle {
      _ = unsafe UnregisterWait(waitHandle)
    }
  }

  try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
    // Set up a callback that immediately resumes the continuation and does no
    // other work.
    let context = unsafe Unmanaged.passRetained(continuation as AnyObject).toOpaque()
    let callback: WAITORTIMERCALLBACK = { context, _ in
      let continuation = unsafe Unmanaged<AnyObject>.fromOpaque(context!).takeRetainedValue() as! CheckedContinuation<Void, any Error>
      continuation.resume()
    }

    // We only want the callback to fire once (and not be rescheduled.) Waiting
    // may take an arbitrarily long time, so let the thread pool know that too.
    let flags = ULONG(WT_EXECUTEONLYONCE | WT_EXECUTELONGFUNCTION)
    guard unsafe RegisterWaitForSingleObject(&waitHandle, processHandle, callback, context, INFINITE, flags) else {
      continuation.resume(throwing: Win32Error(rawValue: GetLastError()))
      return
    }
  }

  var status: DWORD = 0
  guard unsafe GetExitCodeProcess(processHandle, &status) else {
    // The child process terminated but we couldn't get its status back.
    // Assume generic failure.
    return .exitCode(EXIT_FAILURE)
  }

  return .exitCode(CInt(bitPattern: .init(status)))
}
#else
#warning("Platform-specific implementation missing: cannot wait for child processes to exit")
nonisolated(nonsending) func wait(for processID: consuming ProcessID) async throws(any Error) -> ExitStatus {}
#endif
#endif
