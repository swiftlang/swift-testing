//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

internal import _TestingInternals

#if canImport(Synchronization)
internal import Synchronization
#endif

#if hasFeature(Embedded)
/// Keep the process running until all asynchronous work has completed.
///
/// This function is exported by the Concurrency module. We use it in Embedded
/// Swift because `_runAsyncMain()` is not available there.
@_silgen_name("swift_task_asyncMainDrainQueue")
private func _asyncMainDrainQueue() -> Never

/// The task that is responsible for the test run, if any.
private let _task = Mutex<Task<Void, Never>?>(nil)

/// Whether or not the current task is calling `_swift_testing_heartbeat()`.
///
/// The testing library uses this flag to ensure that the heartbeat function is
/// not called recursively. We do not know what the implementation of that
/// function does, and we want to avoid infinite recursion if it e.g. checks
/// some local state and records an issue over and over.
@TaskLocal private var _inHeartbeat = false

@c @implementation
@unsafe
public func swift_testing_embeddedMainWithCompletionHandler(
  _ argc: CInt = 0,
  _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>>? = nil,
  _ envp: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>? = nil,
  _ context: UnsafeMutableRawPointer?,
  _ completionHandler: @escaping @convention(c) @Sendable (_ context: UnsafeMutableRawPointer?, _ exitCode: CInt) -> Void
) -> Void {
  if argc > 0, let argv = unsafe argv {
    let argcArgv = unsafe swift_testing_argc_argv_t(argc: argc, argv: argv)
    unsafe CommandLine._argcArgv.withLock { unsafe $0 = argcArgv }
  } else {
    var argcArgv = unsafe swift_testing_argc_argv_t()
    if unsafe _swift_testing_getArgcArgv(&argcArgv), unsafe argcArgv.argc > 0, unsafe argcArgv.argv != nil {
      unsafe CommandLine._argcArgv.withLock { unsafe $0 = argcArgv }
    }
  }

#if !SWT_NO_ENVIRONMENT_VARIABLES
  if let envp = unsafe envp {
    _ = unsafe Environment._unsafeAddress.compareExchange(expected: nil, desired: envp, ordering: .sequentiallyConsistent)
  } else {
    var envp: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
    if unsafe _swift_testing_getEnvironment(&envp), let envp = unsafe envp {
      _ = unsafe Environment._unsafeAddress.compareExchange(expected: nil, desired: envp, ordering: .sequentiallyConsistent)
    }
  }
#endif

  nonisolated(unsafe) let context = unsafe context
  _task.withLock { task in
    task = Task {
      let exitCode = await entryPoint(passing: nil) { _, _ in
        if !_inHeartbeat {
          $_inHeartbeat.withValue(true) {
            _swift_testing_heartbeat()
          }
        }
      }
      _task.withLock { $0 = nil }
      unsafe completionHandler(context, exitCode)
    }
  }
}

@c @implementation
@unsafe
public func swift_testing_embeddedMain(
  _ argc: CInt = 0,
  _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>>? = nil,
  _ envp: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>? = nil
) -> Never {
  unsafe swift_testing_embeddedMainWithCompletionHandler(argc, argv, envp, nil) { _, exitCode in
    exit(exitCode)
  }
  _asyncMainDrainQueue()
}

@c @implementation
public func swift_testing_embeddedCancel() {
  _task.rawValue?.cancel()
}

// MARK: - Argument storage

extension CommandLine {
  /// Storage for ``arguments``.
  ///
  /// This property is internally accessible due to language constraints. Do not
  /// use it directly outside this file. Use ``arguments`` instead.
  static let _argcArgv = unsafe Mutex(swift_testing_argc_argv_t())
}

#if !SWT_NO_ENVIRONMENT_VARIABLES
extension Environment {
  /// Storage for ``unsafeAddress``.
  ///
  /// This property is internally accessible due to language constraints. Do not
  /// use it directly outside this file. Use ``variable(named:)``,
  /// ``flag(named:)``, or ``get()`` instead.
  static nonisolated(unsafe) let _unsafeAddress = unsafe Atomic<UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?>(nil)
}
#endif
#endif
