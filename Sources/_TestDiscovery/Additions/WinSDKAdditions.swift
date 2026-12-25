//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023–2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if os(Windows)
package import _TestingInternals

extension HMODULE {
  /// A helper type that manages state for ``HMODULE/all``.
  @unsafe private final class _AllState {
    /// The toolhelp snapshot.
    var snapshot: HANDLE?

    /// The module iterator.
    var me = unsafe MODULEENTRY32W()

    deinit {
      if let snapshot = unsafe snapshot {
        unsafe CloseHandle(snapshot)
      }
    }
  }

  /// All modules loaded in the current process.
  ///
  /// - Warning: It is possible for one or more modules in this sequence to be
  ///   unloaded while you are iterating over it. To minimize the risk, do not
  ///   discard the sequence until iteration is complete. Modules containing
  ///   Swift code can never be safely unloaded.
  @diagnose(StrictMemorySafety, as: ignored) // WORKAROUND: https://github.com/swiftlang/swift/issues/95742
  package static var all: some Sequence<HMODULE> {
    @diagnose(StrictMemorySafety, as: error) // WORKAROUND: https://github.com/swiftlang/swift/issues/95742
    let result = unsafe sequence(state: _AllState()) { state in
      if let snapshot = unsafe state.snapshot {
        // We have already iterated over the first module. Return the next one.
        if unsafe Module32NextW(snapshot, &state.me) {
          return unsafe state.me.hModule
        }
      } else {
        // Create a toolhelp snapshot that lists modules.
        guard let snapshot = unsafe CreateToolhelp32Snapshot(DWORD(TH32CS_SNAPMODULE), 0) else {
          return nil
        }
        unsafe state.snapshot = snapshot

        // Initialize the iterator for use by the resulting sequence and return
        // the first module.
        unsafe state.me.dwSize = DWORD(MemoryLayout.stride(ofValue: state.me))
        if unsafe Module32FirstW(snapshot, &state.me) {
          return unsafe state.me.hModule
        }
      }

      // Reached the end of the iteration.
      return nil
    }

    return unsafe result
  }

  /// Get the NT header corresponding to this module.
  ///
  /// - Parameters:
  ///   - body: The function to invoke. A pointer to the module's NT header is
  ///     passed to this function, or `nil` if it could not be found.
  ///
  /// - Returns: Whatever is returned by `body`.
  ///
  /// - Throws: Whatever is thrown by `body`.
  func withNTHeader<R, E>(_ body: (UnsafePointer<IMAGE_NT_HEADERS>?) throws(E) -> R) throws(E) -> R {
    // Get the DOS header (to which the HMODULE directly points, conveniently!)
    // and check it's sufficiently valid for us to walk. The DOS header then
    // tells us where to find the NT header.
    unsafe try withMemoryRebound(to: IMAGE_DOS_HEADER.self, capacity: 1) { dosHeader throws(E) in
      guard unsafe dosHeader.pointee.e_magic == IMAGE_DOS_SIGNATURE,
            let e_lfanew = Int(exactly: unsafe dosHeader.pointee.e_lfanew), e_lfanew > 0 else {
        return try body(nil)
      }

      let ntHeader = unsafe (UnsafeRawPointer(dosHeader) + e_lfanew).assumingMemoryBound(to: IMAGE_NT_HEADERS.self)
      guard unsafe ntHeader.pointee.Signature == IMAGE_NT_SIGNATURE else {
        return try body(nil)
      }
      return unsafe try body(ntHeader)
    }
  }
}
#endif
