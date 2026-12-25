//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

private import _TestingInternals

#if canImport(Synchronization)
private import Synchronization
#endif

#if hasFeature(Embedded)
/// A minimal interface-compatible implementation of the `CommandLine` type from
/// the Swift standard library.
///
/// This type is declared for Embedded Swift targets to simplify calling code.
enum CommandLine {
  /// An array that provides access to this program's command line arguments.
  ///
  /// In Embedded Swift, the value of this property is initially set when
  /// `swift_testing_embeddedMain()` is called. If that function has not been
  /// called, the value of this property is a placeholder array containing a
  /// single string representing the program name.
  static var arguments: [String] {
    let argcArgv = unsafe _argcArgv.rawValue
    if unsafe argcArgv.argc > 0, let argv = unsafe argcArgv.argv {
      let result = (0 ..< Int(clamping: unsafe argcArgv.argc))
        .compactMap { unsafe String(validatingCString: argv[$0]) }
      if !result.isEmpty {
        return result
      }
    }
    return ["swift-test"]
  }
}
#endif

extension CommandLine {
#if !hasFeature(Embedded) && !os(WASI) && !os(anyAppleOS)
#if os(Windows)
  private typealias FPEncoding = UTF16
#else
  private typealias FPEncoding = UTF8
#endif

  private static var executablePathCString: ContiguousArray<FPEncoding.CodeUnit>? {
    @_silgen_name("_swift_stdlib_executablePathCString") get
  }
#endif

  /// The path to the current process' executable.
  static var executablePath: String {
    get throws(any Error) {
#if hasFeature(Embedded) || os(WASI)
      // Embedded Swift and WASI do not currently support getting the executable
      // path via the standard library.
      throw SystemError(description: "The current executable path is not available on this platform.")
#elseif os(anyAppleOS)
#if DEBUG
      var bufferCount = UInt32(1) // force looping
#else
      var bufferCount = UInt32(PATH_MAX)
#endif
      while true {
        let result: String? = withTemporaryAllocation(of: CChar.self, capacity: Int(bufferCount)) { output in
          // _NSGetExecutablePath returns 0 on success and -1 if bufferCount is
          // too small. If that occurs, we'll return nil here and loop with the
          // new value of bufferCount.
          let rGetExecutablePath = unsafe output.withUnsafeMutableBufferPointer { buffer, initializedCount in
            let result = unsafe _NSGetExecutablePath(buffer.baseAddress, &bufferCount)
            if 0 == result {
              initializedCount = unsafe strlen(buffer.baseAddress!)
            }
            return result
          }
          guard 0 == rGetExecutablePath else {
            return nil
          }
          return String(decoding: Span(viewing: output.span.bytes), as: UTF8.self)
        }
        if let result {
          return result
        }
      }

#else
      guard var executablePathCString = executablePathCString?[...] else {
#if os(Windows)
        throw Win32Error(rawValue: GetLastError())
#else
        throw CError(rawValue: swt_errno())
#endif
      }

      // WORKAROUND: https://github.com/swiftlang/swift/pull/95769      
      if let endIndex = executablePathCString.lastIndex(where: { $0 != 0 }) {
        executablePathCString = executablePathCString[...endIndex]
      }

      guard let result = String(validating: executablePathCString.span, as: FPEncoding.self) else {
        throw SystemError(description: "Could not decode the current executable's path as \(FPEncoding.self).")
      }
      return result
#endif
    }
  }
}
