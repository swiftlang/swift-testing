//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if !SWT_NO_BACKTRACE_SYMBOLICATION
private import _TestingInternals

/// A type representing a backtrace or stack trace.
@_spi(Experimental) @_spi(ForToolsIntegrationOnly)
extension Backtrace {
  /// An enumeration describing the symbolication mode to use when handling
  /// events containing backtraces.
  public enum SymbolicationMode: Sendable {
    /// The backtrace should be symbolicated, but no demangling should be
    /// performed.
    case mangled

    /// The backtrace should be symbolicated and Swift symbols should be
    /// demangled if possible.
    ///
    /// "Foreign" symbol names such as those produced by C++ are not demangled.
    case demangled
  }

  /// A type representing an instance of ``Backtrace/Address`` that has been
  /// symbolicated by a call to ``Backtrace/symbolicate(_:)``.
  public struct SymbolicatedAddress: Sendable {
    /// The (unsymbolicated) address from the backtrace.
    public var address: Address

    /// The offset of ``address`` from the start of the corresponding function,
    /// if available.
    ///
    /// If ``address`` could not be resolved to a symbol, the value of this
    /// property is `nil`.
    public var offset: UInt64?

    /// The name of the symbol at ``address``, if available.
    ///
    /// If ``address`` could not be resolved to a symbol, the value of this
    /// property is `nil`.
    public var symbolName: String?
  }

  /// Symbolicate the addresses in this backtrace.
  ///
  /// - Parameters:
  ///   - mode: How to symbolicate the addresses in the backtrace.
  ///
  /// - Returns: An array of strings representing the names of symbols in
  ///   `addresses`.
  ///
  /// If an address in `addresses` cannot be symbolicated, the corresponding
  /// instance of ``SymbolicatedAddress`` in the resulting array has a `nil`
  /// value for its ``Backtrace/SymbolicatedAddress/symbolName`` property.
  public func symbolicate(_ mode: SymbolicationMode) -> [SymbolicatedAddress] {
    var result = addresses.map { SymbolicatedAddress(address: $0) }

#if !SWT_NO_DYNAMIC_LINKING
#if os(anyAppleOS)
    for (i, address) in addresses.enumerated() {
      var info = unsafe Dl_info()
      if unsafe 0 != dladdr(UnsafePointer(bitPattern: UInt(clamping: address)), &info) {
        let offset = unsafe address - Address(clamping: UInt(bitPattern: info.dli_saddr))
        let symbolName = unsafe info.dli_sname.flatMap(String.init(validatingCString:))
        result[i] = SymbolicatedAddress(address: address, offset: offset, symbolName: symbolName)
      }
    }
#elseif os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android)
    // Although these platforms have dladdr(), they do not have symbol names
    // from DWARF binaries by default, only from shared libraries. The standard
    // library's backtracing functionality has implemented sufficient ELF/DWARF
    // parsing to be able to symbolicate Linux backtraces.
    // TODO: adopt the standard library's Backtrace on these platforms
#elseif os(Windows)
    unsafe _withDbgHelpLibrary { hProcess in
      guard let hProcess = unsafe hProcess else {
        return
      }
      for (i, address) in addresses.enumerated() {
        unsafe withUnsafeTemporaryAllocation(of: SYMBOL_INFO_PACKAGEW.self, capacity: 1) { symbolInfo in
          let symbolInfo = unsafe symbolInfo.baseAddress!
          unsafe symbolInfo.pointee.si.SizeOfStruct = ULONG(MemoryLayout<SYMBOL_INFOW>.stride)
          unsafe symbolInfo.pointee.si.MaxNameLen = ULONG(MAX_SYM_NAME)
          var displacement = DWORD64(0)
          if unsafe SymFromAddrW(hProcess, DWORD64(clamping: address), &displacement, symbolInfo.pointer(to: \.si)!) {
            let symbolName = unsafe String.decodeCString(symbolInfo.pointer(to: \.si.Name)!, as: UTF16.self)?.result
            result[i] = unsafe SymbolicatedAddress(address: address, offset: displacement, symbolName: symbolName)
          }
        }
      }
    }
#else
#warning("Platform-specific implementation missing: backtrace symbolication unavailable")
#endif

    if mode != .mangled {
      result = result.map { symbolicatedAddress in
        var symbolicatedAddress = symbolicatedAddress
        if let demangledName = symbolicatedAddress.symbolName.flatMap(_demangle) {
          symbolicatedAddress.symbolName = demangledName
        }
        return symbolicatedAddress
      }
    }
#endif

    return result
  }
}

// MARK: - Codable, JSON.Encodable

#if !SWT_NO_CODABLE
extension Backtrace.SymbolicatedAddress: Codable {}
#endif

extension Backtrace.SymbolicatedAddress: JSON.Encodable {
  func jsonValue(in context: borrowing JSON.EncodingContext) -> JSON.Value {
    var result = [String: JSON.Value]()

    result["address"] = address.jsonValue(in: context)
    result["offset"] = offset?.jsonValue(in: context)
    result["symbolName"] = symbolName?.jsonValue(in: context)

    return .object(result)
  }
}

// MARK: - Swift runtime wrappers

/// Demangle a symbol name.
///
/// - Parameters:
///   - mangledSymbolName: The symbol name to demangle.
///
/// - Returns: The demangled form of `mangledSymbolName` according to the
///   Swift standard library or the platform's C++ standard library, or `nil`
///   if the symbol name could not be demangled.
private func _demangle(_ mangledSymbolName: String) -> String? {
  mangledSymbolName.withCString { mangledSymbolName in
    guard let demangledSymbolName = unsafe swift_demangle(mangledSymbolName, strlen(mangledSymbolName), nil, nil, 0) else {
      return nil
    }
    defer {
      unsafe free(demangledSymbolName)
    }
    return unsafe String(validatingCString: demangledSymbolName)
  }
}

#if os(Windows)
/// Configure the environment to allow calling into the Debug Help library.
///
/// - Parameters:
///   - body: A function to invoke. A process handle valid for use with Debug
///     Help functions is passed in, or `nullptr` if the Debug Help library
///     could not be initialized.
///   - context: An arbitrary pointer to pass to `body`.
///
/// On Windows, the Debug Help library (DbgHelp.lib) is not thread-safe. All
/// calls into it from the Swift runtime and stdlib should route through this
/// function.
private func _withDbgHelpLibrary(_ body: (HANDLE?) -> Void) {
  withoutActuallyEscaping(body) { body in
    unsafe withUnsafePointer(to: body) { context in
      unsafe _swift_win32_withDbgHelpLibrary({ hProcess, context in
        let body = unsafe context!.load(as: ((HANDLE?) -> Void).self)
        unsafe body(hProcess)
      }, unsafe .init(mutating: context))
    }
  }
}
#endif
#endif
