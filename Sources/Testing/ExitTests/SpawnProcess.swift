//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024–2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

internal import _TestingInternals

#if !SWT_NO_PROCESS_SPAWNING
#if SWT_NO_FILE_IO
#error("Platform-specific misconfiguration: support for process spawning requires support for file I/O")
#endif
#if SWT_NO_CONTINUATIONS
#error("Platform-specific misconfiguration: support for process spawning requires support for Swift Concurrency continuations")
#endif

/// A platform-specific value identifying a process running on the current
/// system.
@safe struct ProcessID: Sendable, ~Copyable {
#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD)
  var rawValue: pid_t
#elseif os(Windows)
  nonisolated(unsafe) var rawValue: HANDLE
#else
#warning("Platform-specific implementation missing: process IDs unavailable")
  var rawValue: Never
#endif

  /// Make a copy of this instance.
  ///
  /// - Returns: A copy of this instance.
  ///
  /// This function is unsafe because if the caller is not careful, it could
  /// cause the system to consume the same process ID twice, introducing a PID
  /// reuse bug.
  ///
  /// - Bug: This function is needed because `ExitTest` consumes process IDs
  ///   asynchronously in a structured child task, and we don't have call-once
  ///   closures yet. Once we have call-once closures and `TaskGroup` adopts
  ///   them, we can remove this function.
  @unsafe borrowing func unsafeCopy() -> Self {
#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD)
    Self(rawValue: rawValue)
#elseif os(Windows)
    unsafe Self(rawValue: rawValue)
#else
#warning("Platform-specific implementation missing: process IDs unavailable")
    swt_unreachable()
#endif
  }
}

#if os(Linux) && !SWT_NO_DYNAMIC_LINKING
/// Close file descriptors above a given value when spawing a new process.
///
/// This symbol is provided because the underlying function was added to glibc
/// relatively recently and may not be available on all targets. Checking
/// `__GLIBC_PREREQ()` is insufficient because `_DEFAULT_SOURCE` may not be
/// defined at the point spawn.h is first included.
private let _posix_spawn_file_actions_addclosefrom_np = unsafe symbol(named: "posix_spawn_file_actions_addclosefrom_np").map {
  unsafe castCFunction(at: $0, to: (@convention(c) (UnsafeMutablePointer<posix_spawn_file_actions_t>, CInt) -> CInt).self)
}
#endif

/// Whether or not to start child processes in an immediately suspended state on
/// platforms that support doing so.
///
/// To resume a child process, send the `SIGCONT` signal to its process ID. On
/// Windows, call [`ResumeThread()`](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-resumethread)
/// and pass it a handle to the child process' main thread.
private let _startChildProcessesSuspended = Environment.flag(named: "SWT_START_CHILD_PROCESSES_SUSPENDED") ?? false

/// Spawn a child process.
///
/// - Parameters:
///   - executablePath: The path to the executable to spawn.
///   - arguments: The arguments to pass to the executable, not including the
///     executable path.
///   - environment: The environment block to pass to the executable.
///   - standardInput: If not `nil`, a file handle the child process should
///     inherit as its standard input stream. This file handle must be backed
///     by a file descriptor and be open for reading.
///   - standardOutput: If not `nil`, a file handle the child process should
///     inherit as its standard output stream. This file handle must be backed
///     by a file descriptor and be open for writing.
///   - standardError: If not `nil`, a file handle the child process should
///     inherit as its standard error stream. This file handle must be backed
///     by a file descriptor and be open for writing.
///   - additionalFileHandles: A collection of file handles to inherit in the
///     child process.
///
/// - Returns: A value identifying the process that was spawned. The caller must
///   eventually pass this value to ``wait(for:)`` to avoid leaking system
///   resources.
///
/// - Throws: Any error that prevented the process from spawning.
func spawnExecutable(
  atPath executablePath: String,
  arguments: [String],
  environment: [String: String],
  standardInput: borrowing FileHandle? = nil,
  standardOutput: borrowing FileHandle? = nil,
  standardError: borrowing FileHandle? = nil,
  additionalFileHandles: borrowing Span<FileHandle> = Span()
) throws(any Error) -> ProcessID {
  // Darwin and Linux differ in their optionality for the posix_spawn types we
  // use, so use this typealias to paper over the differences.
#if os(anyAppleOS) || os(FreeBSD) || os(OpenBSD)
  typealias P<T> = T?
#elseif os(Linux)
  typealias P<T> = T
#endif

#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD)
  return try withUnsafeTemporaryAllocation(of: P<posix_spawn_file_actions_t>.self, capacity: 1) { fileActions in
    let fileActions = fileActions.baseAddress!
    let fileActionsInitialized = unsafe posix_spawn_file_actions_init(fileActions)
    guard 0 == fileActionsInitialized else {
      throw CError(rawValue: fileActionsInitialized)
    }
    defer {
      _ = unsafe posix_spawn_file_actions_destroy(fileActions)
    }

    return try withUnsafeTemporaryAllocation(of: P<posix_spawnattr_t>.self, capacity: 1) { attrs in
      let attrs = attrs.baseAddress!
      let attrsInitialized = unsafe posix_spawnattr_init(attrs)
      guard 0 == attrsInitialized else {
        throw CError(rawValue: attrsInitialized)
      }
      defer {
        _ = unsafe posix_spawnattr_destroy(attrs)
      }

      // Flags to set on the attributes value before spawning the process.
      var flags = CShort(0)

      // Reset signal handlers to their defaults.
      withUnsafeTemporaryAllocation(of: sigset_t.self, capacity: 1) { noSignals in
        let noSignals = noSignals.baseAddress!
        unsafe sigemptyset(noSignals)
        unsafe posix_spawnattr_setsigmask(attrs, noSignals)
        flags |= CShort(POSIX_SPAWN_SETSIGMASK)
      }
      withUnsafeTemporaryAllocation(of: sigset_t.self, capacity: 1) { allSignals in
        let allSignals = allSignals.baseAddress!
        unsafe sigfillset(allSignals)
#if os(OpenBSD)
        // On OpenBSD, attempting to set the signal handler for SIGKILL or
        // SIGSTOP will cause the child process of a call to posix_spawn() to
        // exit abnormally with exit code 127. See https://man.openbsd.org/sigaction.2#ERRORS
        unsafe sigdelset(allSignals, SIGKILL)
        unsafe sigdelset(allSignals, SIGSTOP)
#endif
        unsafe posix_spawnattr_setsigdefault(attrs, allSignals);
        flags |= CShort(POSIX_SPAWN_SETSIGDEF)
      }

      // Forward standard I/O streams and any explicitly added file handles.
      var highestFD = max(STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO)
      func inherit(_ fileHandle: borrowing FileHandle, as standardFD: CInt? = nil) throws(any Error) {
        try fileHandle.withUnsafePOSIXFileDescriptor { fd in
          guard let fd else {
            throw SystemError(description: "A child process cannot inherit a file handle without an associated file descriptor. \(fileABugMessage)")
          }
          if let standardFD, standardFD != fd {
            _ = unsafe posix_spawn_file_actions_adddup2(fileActions, fd, standardFD)
          } else {
#if os(anyAppleOS)
            _ = unsafe posix_spawn_file_actions_addinherit_np(fileActions, fd)
#else
            // posix_spawn_file_actions_adddup2() will automatically clear
            // FD_CLOEXEC after forking but before execing even if the old and
            // new file descriptors are equal. This behavior is supported by
            // Glibc ≥ 2.29, FreeBSD, OpenBSD, and Android (Bionic) and is
            // standardized in POSIX.1-2024 (see https://pubs.opengroup.org/onlinepubs/9799919799/functions/posix_spawn_file_actions_adddup2.html
            // and https://www.austingroupbugs.net/view.php?id=411).
            _ = unsafe posix_spawn_file_actions_adddup2(fileActions, fd, fd)
            if let glibcVersion, _slowPath(glibcVersion < VersionNumber(2, 29)) {
              // This system is using an older version of glibc that does not
              // implement FD_CLOEXEC clearing in posix_spawn_file_actions_adddup2(),
              // so we must clear it here in the parent process.
              unsafe try setFD_CLOEXEC(false, onFileDescriptor: fd)
            }
#endif
            highestFD = max(highestFD, fd)
          }
        }
      }
      func inherit(_ fileHandle: borrowing FileHandle?, as standardFD: CInt? = nil) throws(any Error) {
        if fileHandle != nil {
          try inherit(fileHandle!, as: standardFD)
        } else if let standardFD {
          let mode = (standardFD == STDIN_FILENO) ? O_RDONLY : O_WRONLY
          _ = unsafe posix_spawn_file_actions_addopen(fileActions, standardFD, "/dev/null", mode, 0)
        }
      }

      try inherit(standardInput, as: STDIN_FILENO)
      try inherit(standardOutput, as: STDOUT_FILENO)
      try inherit(standardError, as: STDERR_FILENO)
      for i in additionalFileHandles.indices { // TODO: Iterable
        try inherit(additionalFileHandles[i])
      }

#if os(anyAppleOS)
      // Close all other file descriptors open in the parent.
      flags |= CShort(POSIX_SPAWN_CLOEXEC_DEFAULT)
#elseif os(Linux)
#if !SWT_NO_DYNAMIC_LINKING
      // This platform doesn't have POSIX_SPAWN_CLOEXEC_DEFAULT, but we can at
      // least close all file descriptors higher than the highest inherited one.
      _ = unsafe _posix_spawn_file_actions_addclosefrom_np?(fileActions, highestFD + 1)
#endif
#elseif os(FreeBSD)
      // Like Linux, this platform doesn't have POSIX_SPAWN_CLOEXEC_DEFAULT.
      // Unlike Linux, all non-EOL FreeBSD versions (≥13.1) support
      // `posix_spawn_file_actions_addclosefrom_np`, and FreeBSD does not use
      // glibc nor guard symbols behind `_DEFAULT_SOURCE`.
      _ = unsafe posix_spawn_file_actions_addclosefrom_np(fileActions, highestFD + 1)
#elseif os(OpenBSD)
      // OpenBSD does not have posix_spawn_file_actions_addclosefrom_np().
      // However, it does have closefrom(2), which we can call from within the
      // spawned child process if we control its execution.
      var environment = environment
      environment["SWT_CLOSEFROM"] = String(describing: highestFD + 1)
#else
#warning("Platform-specific implementation missing: cannot close unused file descriptors")
#endif

#if os(anyAppleOS)
      // Start the process suspended so we can attach a debugger if needed. We
      // always start the child process in a suspended state even if the
      // "SWT_START_CHILD_PROCESSES_SUSPENDED" environment variable isn't set so that
      // the debugger has a chance to attach to the child.
      flags |= CShort(POSIX_SPAWN_START_SUSPENDED)

      // On Apple platforms, prefer to use the same CPU type/subtype as in the
      // parent process. This ensures that, for example, we don't accidentally
      // spawn a child process as arm64e when the test target it needs to load
      // was only built for arm64 (this is particularly relevant to exit tests).
      if let mh = unsafe _NSGetMachExecuteHeader() {
        var types = [unsafe mh.pointee.cputype, CPU_TYPE_ANY]
        var subtypes = [unsafe mh.pointee.cpusubtype, CPU_SUBTYPE_ANY]
        assert(types.count == subtypes.count, "CPU type list \(types) has \(types.count) entries, but CPU subtype list \(subtypes) has \(subtypes.count) entries. \(fileABugMessage)")
        unsafe posix_spawnattr_setarchpref_np(attrs, types.count, &types, &subtypes, nil)
      }
#endif

      // Set flags; make sure to keep this call below any code that might modify
      // the flags mask!
      _ = unsafe posix_spawnattr_setflags(attrs, flags)

      var argv: [UnsafeMutablePointer<CChar>?] = unsafe [strdup(executablePath)]
      unsafe argv += arguments.lazy.map { unsafe strdup($0) }
      unsafe argv.append(nil)
      defer {
        unsafe argv.forEach { arg in
          unsafe free(arg)
        }
      }

      var environ: [UnsafeMutablePointer<CChar>?] = unsafe environment.map { unsafe strdup("\($0.key)=\($0.value)") }
      unsafe environ.append(nil)
      defer {
        unsafe environ.forEach { environ in
          unsafe free(environ)
        }
      }

      var pid = pid_t()
      let processSpawned = unsafe posix_spawn(&pid, executablePath, fileActions, attrs, argv, environ)
      guard 0 == processSpawned else {
        throw CError(rawValue: processSpawned)
      }
#if os(anyAppleOS)
      if !_startChildProcessesSuspended {
        // Resume the process.
        _ = kill(pid, SIGCONT) // ignore-unacceptable-language
      }
#endif
      return ProcessID(rawValue: pid)
    }
  }
#elseif os(Windows)
  return unsafe try _withStartupInfoEx(attributeCount: 1) { startupInfo in
    func inherit(_ fileHandle: borrowing FileHandle) throws(any Error) -> HANDLE? {
      try fileHandle.withUnsafeWindowsHANDLE { windowsHANDLE in
        guard let windowsHANDLE = unsafe windowsHANDLE else {
          throw SystemError(description: "A child process cannot inherit a file handle without an associated Windows handle. \(fileABugMessage)")
        }

        // Ensure the file handle can be inherited by the child process.
        guard unsafe SetHandleInformation(windowsHANDLE, DWORD(HANDLE_FLAG_INHERIT), DWORD(HANDLE_FLAG_INHERIT)) else {
          throw Win32Error(rawValue: GetLastError())
        }

        return unsafe windowsHANDLE
      }
    }
    func inherit(_ fileHandle: borrowing FileHandle?) throws(any Error) -> HANDLE? {
      if fileHandle != nil {
        return unsafe try inherit(fileHandle!)
      } else {
        return nil
      }
    }

    // Forward standard I/O streams.
    unsafe startupInfo.pointee.StartupInfo.hStdInput = try inherit(standardInput)
    unsafe startupInfo.pointee.StartupInfo.hStdOutput = try inherit(standardOutput)
    unsafe startupInfo.pointee.StartupInfo.hStdError = try inherit(standardError)
    unsafe startupInfo.pointee.StartupInfo.dwFlags |= STARTF_USESTDHANDLES

    // Ensure standard I/O streams and any explicitly added file handles are
    // inherited by the child process.
    var inheritedHandles = unsafe [HANDLE?](repeating: nil, count: additionalFileHandles.count + 3)
    unsafe inheritedHandles[0] = startupInfo.pointee.StartupInfo.hStdInput
    unsafe inheritedHandles[1] = startupInfo.pointee.StartupInfo.hStdOutput
    unsafe inheritedHandles[2] = startupInfo.pointee.StartupInfo.hStdError
    for i in additionalFileHandles.indices {
      unsafe inheritedHandles[i + 3] = try inherit(additionalFileHandles[i])
    }
    unsafe inheritedHandles = inheritedHandles.filter { unsafe $0 != nil }
    var inheritedHandlesSpan = unsafe inheritedHandles.mutableSpan

    return try inheritedHandlesSpan.withUnsafeMutableBufferPointer { inheritedHandles in
      _ = unsafe UpdateProcThreadAttribute(
        startupInfo.pointee.lpAttributeList,
        0,
        swt_PROC_THREAD_ATTRIBUTE_HANDLE_LIST(),
        inheritedHandles.baseAddress!,
        SIZE_T(MemoryLayout<HANDLE>.stride * inheritedHandles.count),
        nil,
        nil
      )

      let commandLine = _escapeCommandLine(CollectionOfOne(executablePath) + arguments)
      let environ = environment.map { "\($0.key)=\($0.value)" }.joined(separator: "\0") + "\0\0"

      // CreateProcessW() may modify the command line argument, so we must make
      // a mutable copy of it. (environ is also passed as a mutable raw pointer,
      // but it is not documented as actually being mutated.)
      let commandLineCopy = commandLine.withCString(encodedAs: UTF16.self) { unsafe _wcsdup($0) }
      defer {
        unsafe free(commandLineCopy)
      }

      // On Windows, a process holds a reference to its current working
      // directory, which prevents other processes from deleting it. This causes
      // code to fail if it tries to set the working directory to a temporary
      // path. SEE: https://github.com/swiftlang/swift-testing/issues/1209
      //
      // This problem manifests for us when we spawn a child process without
      // setting its working directory, which causes it to default to that of
      // the parent process. To avoid this problem, we set the working directory
      // of the new process to the root directory of the boot volume (which is
      // unlikely to be deleted, one hopes).
      //
      // SEE: https://devblogs.microsoft.com/oldnewthing/20101109-00/?p=12323
      let workingDirectoryPath = rootDirectoryPath

      var flags = DWORD(CREATE_NO_WINDOW) | DWORD(CREATE_UNICODE_ENVIRONMENT) | DWORD(EXTENDED_STARTUPINFO_PRESENT)

      // Start the process suspended so we can attach a debugger if needed. We
      // always start the child process in a suspended state even if the
      // "SWT_START_CHILD_PROCESSES_SUSPENDED" environment variable isn't set so that
      // the debugger has a chance to attach to the child.
      flags |= DWORD(CREATE_SUSPENDED)

      let processHandle = try environ.withCString(encodedAs: UTF16.self) { environ in
        try workingDirectoryPath.withCString(encodedAs: UTF16.self) { workingDirectoryPath in
          var processInfo = unsafe PROCESS_INFORMATION()

          guard unsafe CreateProcessW(
            nil,
            commandLineCopy,
            nil,
            nil,
            true, // bInheritHandles
            flags,
            .init(mutating: environ),
            workingDirectoryPath,
            startupInfo.pointer(to: \.StartupInfo)!,
            &processInfo
          ) else {
            throw Win32Error(rawValue: GetLastError())
          }

          if !_startChildProcessesSuspended {
            // Resume the process.
            _ = unsafe ResumeThread(processInfo.hThread!)
          }

          _ = unsafe CloseHandle(processInfo.hThread)
          return unsafe processInfo.hProcess!
        }
      }
      return unsafe ProcessID(rawValue: processHandle)
    }
  }
#else
#warning("Platform-specific implementation missing: process spawning unavailable")
  throw SystemError(description: "Exit tests are unimplemented on this platform.")
#endif
}

// MARK: -

#if os(Windows)
/// Create a temporary instance of `STARTUPINFOEXW` to pass to
/// `CreateProcessW()`.
///
/// - Parameters:
///   - attributeCount: The number of attributes to make space for in the
///     resulting structure's attribute list.
///   - body: A function to invoke. A temporary, mutable pointer to an instance
///     of `STARTUPINFOEXW` is passed to this function.
///
/// - Returns: Whatever is returned by `body`.
///
/// - Throws: Whatever is thrown while creating the startup info structure or
///   its attribute list, or whatever is thrown by `body`.
private func _withStartupInfoEx<R, E>(
  attributeCount: Int = 0,
  _ body: (UnsafeMutablePointer<STARTUPINFOEXW>) throws(E) -> R
) throws(any Error) -> R where R: ~Copyable {
  // Initialize the startup info structure.
  var startupInfo = unsafe STARTUPINFOEXW()
  unsafe startupInfo.StartupInfo.cb = DWORD(MemoryLayout.size(ofValue: startupInfo))

  guard attributeCount > 0 else {
    return unsafe try body(&startupInfo)
  }

  // Initialize an attribute list of sufficient size for the specified number of
  // attributes. Alignment is a problem because LPPROC_THREAD_ATTRIBUTE_LIST is
  // an opaque pointer and we don't know the alignment of the underlying data.
  // We *should* use the alignment of C's max_align_t, but it is defined using a
  // C++ using statement on Windows and isn't imported into Swift. So, 16 it is.
  var attributeListByteCount = SIZE_T(0)
  _ = unsafe InitializeProcThreadAttributeList(nil, DWORD(attributeCount), 0, &attributeListByteCount)
  return try withUnsafeTemporaryAllocation(byteCount: Int(attributeListByteCount), alignment: 16) { attributeList in
    let attributeList = LPPROC_THREAD_ATTRIBUTE_LIST(attributeList.baseAddress!)
    guard unsafe InitializeProcThreadAttributeList(attributeList, DWORD(attributeCount), 0, &attributeListByteCount) else {
      throw Win32Error(rawValue: GetLastError())
    }
    defer {
      unsafe DeleteProcThreadAttributeList(attributeList)
    }
    unsafe startupInfo.lpAttributeList = attributeList

    return unsafe try body(&startupInfo)
  }
}

/// Construct an escaped command line string suitable for passing to
/// `CreateProcessW()`.
///
/// - Parameters:
///   - arguments: The arguments, including the executable path, to include in
///     the command line string.
///
/// - Returns: A command line string. This string can later be parsed with
///   `CommandLineToArgvW()`.
///
/// Windows processes are responsible for handling their own command-line
/// escaping. This function is adapted from the code in
/// swift-corelibs-foundation (see `quoteWindowsCommandLine()`) which was
/// itself adapted from code [published by Microsoft](https://learn.microsoft.com/en-us/archive/blogs/twistylittlepassagesallalike/everyone-quotes-command-line-arguments-the-wrong-way)
/// (ADO 8992662).
private func _escapeCommandLine(_ arguments: [String]) -> String {
  return arguments.lazy
    .map { arg in
      if !arg.contains(where: {" \t\n\"".contains($0)}) {
        return arg
      }

      var quoted = "\""
      var unquoted = arg.unicodeScalars
      while !unquoted.isEmpty {
        guard let firstNonBackslash = unquoted.firstIndex(where: { $0 != "\\" }) else {
          let backslashCount = unquoted.count
          quoted.append(String(repeating: "\\", count: backslashCount * 2))
          break
        }
        let backslashCount = unquoted.distance(from: unquoted.startIndex, to: firstNonBackslash)
        if (unquoted[firstNonBackslash] == "\"") {
          quoted.append(String(repeating: "\\", count: backslashCount * 2 + 1))
          quoted.append(String(unquoted[firstNonBackslash]))
        } else {
          quoted.append(String(repeating: "\\", count: backslashCount))
          quoted.append(String(unquoted[firstNonBackslash]))
        }
        unquoted.removeFirst(backslashCount + 1)
      }
      quoted.append("\"")
      return quoted
    }.joined(separator: " ")
}
#endif

/// Spawn a child process and wait for it to terminate.
///
/// - Parameters:
///   - executablePath: The path to the executable to spawn.
///   - arguments: The arguments to pass to the executable, not including the
///     executable path.
///   - environment: The environment block to pass to the executable.
///
/// - Returns: The exit status of the spawned process.
///
/// - Throws: Any error that prevented the process from spawning or its exit
///   condition from being read.
///
/// This function is a convenience that spawns the given process and waits for
/// it to terminate. It is primarily for use by other targets in this package
/// such as its cross-import overlays.
package nonisolated(nonsending) func spawnExecutableAtPathAndWait(
  _ executablePath: String,
  arguments: [String] = [],
  environment: [String: String] = [:]
) async throws(any Error) -> ExitStatus {
  let processID = try spawnExecutable(atPath: executablePath, arguments: arguments, environment: environment)
  return try await wait(for: processID)
}
#endif
