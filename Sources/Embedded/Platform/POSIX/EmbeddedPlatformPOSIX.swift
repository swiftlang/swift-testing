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
private import Synchronization
#endif

#if hasFeature(Embedded)
/// Whether or not this system uses the GNU C Library.
private let _isGNUCLibrary: Bool = {
  var ignored = (CInt(0), CInt(0))
  return unsafe swt_getGNUCLibraryVersion(&ignored.0, &ignored.1)
}()

/// Storage for `_swift_testing_getArgcArgv()`.
private let _argcArgv = unsafe Mutex(swift_testing_argc_argv_t())

/// A constructor function that is called automatically, which we use to capture
/// the early values of `argc` and `argv` where available.
@section(".init_array.65535") @used
private let _captureArgcArgv: @convention(c) (CInt, UnsafeMutablePointer<UnsafeMutablePointer<CChar>>?, UnsafeRawPointer?) -> Void = { argc, argv, _ in
  guard _isGNUCLibrary else {
    // The arguments to this function are non-standard and provided when using
    // the GNU C Library only.
    return
  }

  guard argc > 0, let argv = unsafe argv else {
    // Nothing to store.
    return
  }

  let argcArgv = unsafe swift_testing_argc_argv_t(argc: argc, argv: argv)
  _argcArgv.withLock { unsafe $0 = argcArgv }
}

@c @implementation func _swift_testing_getArgcArgv(_ outArgcArgv: UnsafeMutablePointer<swift_testing_argc_argv_t>) -> CBool {
  guard _isGNUCLibrary else {
    return false
  }

  let argcArgv = unsafe _argcArgv.withLock { unsafe $0 }
  unsafe outArgcArgv.initialize(to: argcArgv)
  return true
}

#if !SWT_NO_ENVIRONMENT_VARIABLES
@c @implementation func _swift_testing_getEnvironment(_ outEnvironment: UnsafeMutablePointer<UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?>) -> CBool {
  unsafe outEnvironment.initialize(to: environ)
  return true
}
#endif

/// Storage for `_swift_testing_getEmbeddedTargetInfo()`.
private nonisolated(unsafe) let _embeddedTargetInfo: UnsafeMutablePointer<CChar>? = {
  var name = utsname()
  guard unsafe 0 == uname(&name) else {
    return nil
  }

  return withUnsafeBytes(of: name.release) { release in
    unsafe release.withMemoryRebound(to: CChar.self) { release in
      withUnsafeBytes(of: name.version) { version in
        unsafe version.withMemoryRebound(to: CChar.self) { version in
          unsafe withVaList([release.baseAddress!, version.baseAddress!]) { args in
            withUnsafeTemporaryAllocation(of: CChar.self, capacity: release.count + version.count + 16) { buffer in
              _ = unsafe vsnprintf(buffer.baseAddress!, buffer.count, "%s (%s)", args)
              return unsafe strdup(buffer.baseAddress!)
            }
          }
        }
      }
    }
  }
}()

@c @implementation func _swift_testing_getEmbeddedTargetInfo(_ outEmbeddedTargetInfo: UnsafeMutablePointer<UnsafePointer<CChar>?>) -> CBool {
  unsafe outEmbeddedTargetInfo.initialize(to: _embeddedTargetInfo)
  return unsafe _embeddedTargetInfo != nil
}

#if !SWT_NO_FILE_IO
/// Get the console capabilities for the given file handle.
///
/// This declaration is provided because this module does not directly link to
/// the testing library. For more information, see the declaration of this
/// symbol in the main testing library target.
@_extern(c) private func _swift_testing_getConsoleCapabilitiesForFILE(
  _ fileHandle: SWT_FILEHandle,
  _ outConsoleCapabilities: UnsafeMutablePointer<swift_testing_console_capabilities_t>
) -> CBool
#endif

@c @implementation func _swift_testing_getConsoleCapabilities(_ outConsoleCapabilities: UnsafeMutablePointer<swift_testing_console_capabilities_t>) -> CBool {
#if !SWT_NO_FILE_IO
  unsafe _swift_testing_getConsoleCapabilitiesForFILE(swt_stderr(), outConsoleCapabilities)
#else
  false
#endif
}
#endif
