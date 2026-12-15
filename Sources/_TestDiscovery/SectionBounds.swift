//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023–2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

private import _TestingInternals
#if _runtime(_ObjC)
private import ObjectiveC
#endif

/// A structure describing the bounds of a Swift metadata section.
@safe struct SectionBounds: Sendable, BitwiseCopyable {
  /// The base address of the image containing the section, if known.
  ///
  /// @Comment {
  ///   This property is considered memory-safe because its value is supplied by
  ///   the operating system and the testing library does not dereference it
  ///   after discovery is complete.
  /// }
  @safe nonisolated(unsafe) var imageAddress: UnsafeRawPointer?

  /// The in-memory representation of the section.
  private nonisolated(unsafe) var _buffer: UnsafeRawBufferPointer

  /// A raw view of the underlying section.
  var bytes: RawSpan {
    @_lifetime(borrow self)
    borrowing get {
      unsafe _buffer.bytes
    }
  }

  @safe fileprivate init(imageAddress: UnsafeRawPointer?, buffer: UnsafeRawBufferPointer) {
    unsafe self.imageAddress = imageAddress
    unsafe self._buffer = buffer
  }

  /// An enumeration describing the different sections discoverable by the
  /// testing library.
  enum Kind: Int, Equatable, Hashable, CaseIterable {
    /// The test content metadata section.
    case testContent
  }

  /// All section bounds of the given kind found in the current process.
  ///
  /// - Parameters:
  ///   - kind: Which kind of metadata section to return.
  ///
  /// - Returns: A sequence of structures describing the bounds of metadata
  ///   sections of the given kind found in the current process.
  static func all(_ kind: Kind) -> some Sequence<SectionBounds> {
    _sectionBounds(kind)
  }
}

#if os(anyAppleOS) && objectFormat(MachO) && !SWT_NO_DYNAMIC_LINKING
// MARK: - Apple implementation

extension SectionBounds.Kind {
  /// The Mach-O segment and section name for this instance as a pair of
  /// null-terminated UTF-8 C strings and pass them to a function.
  ///
  /// The values of this property are instances of `StaticString` rather than
  /// `String` because the latter's inner storage is sometimes backed by
  /// Objective-C and touching it here can cause a recursive access to an
  /// internal libobjc lock, whereas `StaticString`'s internal storage is
  /// immediately available.
  fileprivate var segmentAndSectionName: (segmentName: StaticString, sectionName: StaticString) {
    switch self {
    case .testContent:
      ("__DATA_CONST", "__swift5_tests")
    }
  }
}

/// Find the section bounds of the given kind in the given Mach header.
///
/// - Parameters:
///   - kind: Which kind of metadata section to find.
///   - mh: The Mach header of the image to inspect.
///
/// - Returns: A new instance of ``SectionBounds`` for the given inputs, or
///   `nil` if one is not present.
private func _findSectionBounds(_ kind: SectionBounds.Kind, in mh: UnsafePointer<mach_header>) -> SectionBounds? {
#if _pointerBitWidth(_64)
  let mh = unsafe UnsafeRawPointer(mh).assumingMemoryBound(to: mach_header_64.self)
#endif

  // Ignore this Mach header if it is in the shared cache. On platforms that
  // support it (Darwin), most system images are contained in this range.
  // System images can be expected not to contain test declarations, so we
  // don't need to walk them.
  guard unsafe 0 == mh.pointee.flags & MH_DYLIB_IN_CACHE else {
    return nil
  }

  // If this image contains the Swift section(s) we need, construct the
  // resulting value.
  let (segmentName, sectionName) = kind.segmentAndSectionName
  var size = CUnsignedLong(0)
  guard let start = unsafe getsectiondata(mh, segmentName.utf8Start, sectionName.utf8Start, &size), size > 0 else {
    return nil
  }

  let buffer = unsafe UnsafeRawBufferPointer(start: start, count: Int(clamping: size))
  return SectionBounds(imageAddress: mh, buffer: buffer)
}

/// The Apple-specific implementation of ``SectionBounds/all(_:)``.
///
/// - Parameters:
///   - kind: Which kind of metadata section to return.
///
/// - Returns: An array of structures describing the bounds of all known test
///   content sections in the current process.
private func _sectionBounds(_ kind: SectionBounds.Kind) -> [SectionBounds] {
#if _runtime(_ObjC)
  if #available(_objcCopyImageHeadersAPI, *) {
    var imageCount = UInt32(0)
    if let imageHeaders = unsafe swt_objc_copyImageHeaders(&imageCount) {
      defer {
        unsafe free(imageHeaders)
      }
      return unsafe UnsafeBufferPointer(start: imageHeaders, count: Int(clamping: imageCount))
        .compactMap { unsafe _findSectionBounds(kind, in: $0) }
    }
  }

  var imageCount = UInt32(0)
  if let imageNames = unsafe swt_objc_copyImageNames(&imageCount) {
    defer {
      unsafe free(imageNames)
    }
    return unsafe UnsafeBufferPointer(start: imageNames, count: Int(clamping: imageCount))
      .compactMap { imageName in
        guard let handle = unsafe dlopen(imageName, RTLD_NOLOAD | RTLD_LAZY) else {
          return nil
        }
        defer {
          unsafe dlclose(handle)
        }
        guard let mh = unsafe _dyld_get_dlopen_image_header(handle) else {
          return nil
        }
        return unsafe _findSectionBounds(kind, in: mh)
      }
  }
#endif

  // Fall back to a linear walk of all loaded images known to dyld using an
  // older, thread-unsafe API.
  //
  // There is an inherent race condition here because an image might be loaded
  // or unloaded on another thread while we're running this loop (hence using
  // Objective-C API whenever possible).
  //
  // Unloading images is uncommon on Darwin in the first place. In a typical
  // test process, this code will run after the initial image load operation and
  // before any significant third-party code starts to run, so we should be in a
  // period of dyld quiesence and should not encounter any unloaded images
  // unless we're very unlucky.
  return unsafe (0 ..< _dyld_image_count())
    .compactMap { unsafe _dyld_get_image_header($0) }
    .compactMap { unsafe _findSectionBounds(kind, in: $0) }
}

#elseif objectFormat(ELF) && !SWT_NO_DYNAMIC_LINKING
// MARK: - ELF implementation

private import SwiftShims // For MetadataSections

/// The ELF-specific implementation of ``SectionBounds/all(_:)``.
///
/// - Parameters:
///   - kind: Which kind of metadata section to return.
///
/// - Returns: An array of structures describing the bounds of all known test
///   content sections in the current process.
private func _sectionBounds(_ kind: SectionBounds.Kind) -> [SectionBounds] {
  struct Context {
    var kind: SectionBounds.Kind
    var result = [SectionBounds]()
  }
  var context = Context(kind: kind)

  withUnsafeMutablePointer(to: &context) { context in
    unsafe swift_enumerateAllMetadataSections({ sections, context in
      let context = unsafe context.assumingMemoryBound(to: Context.self)

      let version = unsafe sections.load(as: UInt.self)
      guard unsafe context.pointee.kind != .testContent || version >= 4 else {
        // This structure is too old to contain the swift5_tests field.
        return true
      }
      let sections = unsafe sections.load(as: MetadataSections.self)

      let range = switch unsafe context.pointee.kind {
      case .testContent:
        unsafe sections.swift5_tests
      }
      let start = unsafe UnsafeRawPointer(bitPattern: range.start)
      let size = Int(clamping: range.length)
      if let start = unsafe start, size > 0 {
        let buffer = unsafe UnsafeRawBufferPointer(start: start, count: size)
        let sb = unsafe SectionBounds(imageAddress: sections.baseAddress, buffer: buffer)

        unsafe context.pointee.result.append(sb)
      }

      return true
    }, context)
  }

  return context.result
}

#elseif os(Windows) && objectFormat(COFF)
// MARK: - Windows implementation

/// Find the section with the given name in the given module.
///
/// - Parameters:
///   - sectionName: The name of the section to look for. Long section names are
///     not supported.
///   - hModule: The module to inspect.
///
/// - Returns: A structure describing the given section, or `nil` if the section
///   could not be found.
private func _findSection(named sectionName: String, in hModule: HMODULE) -> [SectionBounds] {
  unsafe hModule.withNTHeader { ntHeader in
    guard let ntHeader = unsafe ntHeader else {
      return []
    }

    let sectionHeaders = unsafe UnsafeBufferPointer(
      start: swt_IMAGE_FIRST_SECTION(ntHeader),
      count: Int(clamping: max(0, ntHeader.pointee.FileHeader.NumberOfSections))
    )
    return unsafe sectionHeaders.lazy
      .filter { sectionHeader in
        // FIXME: Handle longer names ("/%u") from string table
        withUnsafeBytes(of: sectionHeader.Name) { thisSectionName in
          unsafe 0 == strncmp(sectionName, thisSectionName.baseAddress!, Int(IMAGE_SIZEOF_SHORT_NAME))
        }
      }.compactMap { sectionHeader in
        guard let virtualAddress = Int(exactly: sectionHeader.VirtualAddress), virtualAddress > 0 else {
          return nil
        }

        var buffer = unsafe UnsafeRawBufferPointer(
          start: UnsafeRawPointer(hModule) + virtualAddress,
          count: Int(clamping: min(max(0, sectionHeader.Misc.VirtualSize), max(0, sectionHeader.SizeOfRawData)))
        )

        // Skip over the leading and trailing zeroed uintptr_t values if they're
        // present. These values are emitted by older versions of SwiftRT-COFF.cpp
        // into all Swift images. SEE: https://github.com/swiftlang/swift/issues/87650
        if buffer.count > 2 * MemoryLayout<UInt>.stride {
          let firstPointerValue = unsafe buffer.baseAddress!.loadUnaligned(as: UInt.self)
          let lastPointerValue = unsafe ((buffer.baseAddress! + buffer.count) - MemoryLayout<UInt>.stride).loadUnaligned(as: UInt.self)
          if firstPointerValue == 0 && lastPointerValue == 0 {
            unsafe buffer = UnsafeRawBufferPointer(
              rebasing: buffer
                .dropFirst(MemoryLayout<UInt>.stride)
                .dropLast(MemoryLayout<UInt>.stride)
            )
          }
        }

        return SectionBounds(imageAddress: hModule, buffer: buffer)
      }
  }
}

/// The Windows-specific implementation of ``SectionBounds/all(_:)``.
///
/// - Parameters:
///   - kind: Which kind of metadata section to return.
///
/// - Returns: An array of structures describing the bounds of all known test
///   content sections in the current process.
///
/// This implementation is always used on Windows (even when the testing library
/// is statically linked.)
private func _sectionBounds(_ kind: SectionBounds.Kind) -> some Sequence<SectionBounds> {
  let sectionName = switch kind {
  case .testContent:
    ".sw5test"
  }
  return unsafe HMODULE.all.lazy
    .compactMap { unsafe _findSection(named: sectionName, in: $0) }
    .joined()
}

#elseif !SWT_NO_DYNAMIC_LINKING
// MARK: - Missing dynamic implementation

/// The fallback implementation of ``SectionBounds/all(_:)`` for platforms that
/// support dynamic linking.
///
/// - Parameters:
///   - kind: Ignored.
///
/// - Returns: The empty array.
private func _sectionBounds(_ kind: SectionBounds.Kind) -> EmptyCollection<SectionBounds> {
#warning("Platform-specific implementation missing: Runtime test discovery unavailable (dynamic)")
  return EmptyCollection()
}

#else
// MARK: - Statically-linked implementation

/// A type representing the upper or lower bound of a metadata section.
///
/// This type is move-only and instances of it are declared as global mutable
/// variables below to ensure that they have fixed addresses. Use the `..<`
/// operator to get a range of addresses from two instances of this type.
///
/// On platforms that use static linkage and have well-defined bounds symbols,
/// those symbols are imported into Swift below using the experimental
/// `@_silgen_name` attribute.
private struct _SectionBound: Sendable, ~Copyable {
  /// A property that forces the structure to have an in-memory representation.
  private var _storage: CChar = 0

  static func ..<(lhs: inout Self, rhs: inout Self) -> Range<UnsafeRawPointer> {
    withUnsafeMutablePointer(to: &lhs) { lhs in
      withUnsafeMutablePointer(to: &rhs) { rhs in
        unsafe UnsafeRawPointer(lhs) ..< UnsafeRawPointer(rhs)
      }
    }
  }
}

#if objectFormat(MachO)
private nonisolated(unsafe) let _imageAddress: UnsafeRawPointer? = #dsohandle
@_silgen_name(raw: "section$start$__DATA_CONST$__swift5_tests") private nonisolated(unsafe) var _testContentSectionBegin: _SectionBound
@_silgen_name(raw: "section$end$__DATA_CONST$__swift5_tests") private nonisolated(unsafe) var _testContentSectionEnd: _SectionBound
#elseif objectFormat(ELF)
private nonisolated(unsafe) let _imageAddress = swt_ehdr_start()
@_silgen_name(raw: "__start_swift5_tests") private nonisolated(unsafe) var _testContentSectionBegin: _SectionBound
@_silgen_name(raw: "__stop_swift5_tests") private nonisolated(unsafe) var _testContentSectionEnd: _SectionBound
#elseif objectFormat(Wasm)
private nonisolated(unsafe) let _imageAddress: UnsafeRawPointer? = nil
@_silgen_name(raw: "__start_swift5_tests") private nonisolated(unsafe) var _testContentSectionBegin: _SectionBound
@_silgen_name(raw: "__stop_swift5_tests") private nonisolated(unsafe) var _testContentSectionEnd: _SectionBound
#else
#warning("Platform-specific implementation missing: Runtime test discovery unavailable (static)")
private nonisolated(unsafe) let _imageAddress: UnsafeRawPointer? = nil
private nonisolated(unsafe) let _testContentSectionBegin = unsafe UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 16)
private nonisolated(unsafe) let _testContentSectionEnd = unsafe _testContentSectionBegin
#endif

/// The common implementation of ``SectionBounds/all(_:)`` for platforms that do
/// not support dynamic linking.
///
/// - Parameters:
///   - kind: Which kind of metadata section to return.
///
/// - Returns: A structure describing the bounds of the type metadata section
///   contained in the same image as the testing library itself.
private func _sectionBounds(_ kind: SectionBounds.Kind) -> CollectionOfOne<SectionBounds> {
  let range = switch kind {
  case .testContent:
    unsafe _testContentSectionBegin ..< _testContentSectionEnd
  }
  let buffer = unsafe UnsafeRawBufferPointer(start: range.lowerBound, count: range.count)
  let sb = unsafe SectionBounds(imageAddress: _imageAddress, buffer: buffer)
  return CollectionOfOne(sb)
}
#endif
