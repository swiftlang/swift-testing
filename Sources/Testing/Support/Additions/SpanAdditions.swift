//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if canImport(_TestingInternals)
private import _TestingInternals
#endif

extension Span {
  /// Test whether the span contains an element matching a predicate function.
  ///
  /// - Parameters:
  ///   - predicate: The predicate function with which to compare elements.
  ///
  /// - Returns: Whether or not this span contains some element `e` where the
  ///   expression `predicate(e)` equals `true`.
  func contains(where predicate: (Element) -> Bool) -> Bool {
    withUnsafeBufferPointer { buffer in
      unsafe buffer.contains(where: predicate)
    }
  }

  /// Test whether every element of the span matches a predicate function.
  ///
  /// - Parameters:
  ///   - predicate: The predicate function with which to compare elements.
  ///
  /// - Returns: Whether or not `predicate(e)` equals `true` for every element
  ///   `e` in this span.
  func allSatisfy(_ predicate: (Element) -> Bool) -> Bool {
    withUnsafeBufferPointer { buffer in
      unsafe buffer.allSatisfy(predicate)
    }
  }
}

extension Span where Element: BinaryInteger, Element.Magnitude == UInt8 {
  /// Find the given element within this span.
  ///
  /// - Parameters:
  ///   - element: An element to search for in `self`.
  ///
  /// - Returns: The first index in `self` where the element equals `element`,
  ///   or `nil` if `element` was not found. If `self` is empty, returns `nil`.
  func firstIndex(of element: Element) -> Index? {
    if isEmpty {
      return nil
    }
    return withUnsafeBufferPointer { buffer in
#if canImport(_TestingInternals)
      // NOTE: Collection.firstIndex(of:) is very slow in DEBUG configuration
      // because it is completely unspecialized, so drop to memchr() when
      // available to find the range.
      guard let address = unsafe memchr(buffer.baseAddress!, CInt(element), buffer.count) else {
        return nil
      }
      return unsafe UnsafeRawPointer(address) - UnsafeRawPointer(buffer.baseAddress!)
#else
      return unsafe buffer.firstIndex(of: element)
#endif
    }
  }

  /// Find the given smaller span within this span.
  ///
  /// - Parameters:
  ///   - other: Another span to search for in `self`.
  ///
  /// - Returns: The first range in `self` equalling `other`, or `nil` if
  ///   `other` was not found. If either `self` or `other` is empty, returns
  ///   `nil`.
  func firstRange(of other: borrowing Self) -> Range<Index>? {
    if isEmpty || other.isEmpty {
      return nil
    }
    return other.withUnsafeBufferPointer { other in
      withUnsafeBufferPointer { buffer in
#if canImport(_TestingInternals) && !os(Windows) // Windows doesn't have memmem()
        // NOTE: Collection.firstRange(of:) is very slow in DEBUG configuration
        // because it is completely unspecialized, so drop to memmem() when
        // available to find the range.
        guard let address = unsafe memmem(buffer.baseAddress!, buffer.count, other.baseAddress!, other.count) else {
          return nil
        }
        let offset = unsafe UnsafeRawPointer(address) - UnsafeRawPointer(buffer.baseAddress!)
        return offset ..< (offset + other.count)
#else
        return unsafe buffer.firstRange(of: other)
#endif
      }
    }
  }
}

// MARK: -

extension ContiguousArray {
  /// Construct a contiguous array from a span.
  ///
  /// - Parameters:
  ///   - span: The span to construct the array from. The elements of this span
  ///     are copied into the result.
  init(_ span: Span<Element>) {
    self = unsafe span.withUnsafeBufferPointer(Self.init)
  }

  /// Append a span to this contiguous array.
  ///
  /// - Parameters:
  ///   - span: The span to append to `self`.
  mutating func append(contentsOf span: Span<Element>) {
    span.withUnsafeBufferPointer { unsafe self.append(contentsOf: $0) }
  }
}

// MARK: -

extension String {
  /// Create a string by decoding the given Unicode span.
  ///
  /// - Parameters:
  ///   - span: The span to decode. This span must contain valid Unicode code
  ///     points encoded as `unicodeEncoding`.
  ///   - unicodeEncoding: The Unicode encoding used to encode `span`.
  init<U>(decoding span: Span<U.CodeUnit>, as unicodeEncoding: U.Type) where U: Unicode.Encoding {
    self = span.withUnsafeBufferPointer { unsafe Self(decoding: $0, as: unicodeEncoding) }
  }

  /// Create a string by decoding and validating the given Unicode span.
  ///
  /// - Parameters:
  ///   - span: The span to decode. This span must contain valid Unicode code
  ///     points encoded as `unicodeEncoding`.
  ///   - unicodeEncoding: The Unicode encoding used to encode `span`.
  ///
  /// If the string could not be decoded, this initializer returns `nil`.
  @available(_stringInitValidatingAPI, *)
  init?<U>(validating span: Span<U.CodeUnit>, as unicodeEncoding: U.Type) where U: Unicode.Encoding {
    let result = span.withUnsafeBufferPointer { unsafe Self(validating: $0, as: unicodeEncoding) }
    guard let result else {
      return nil
    }
    self = result
  }

  /// Create a string by decoding and validating the given span containing a
  /// `NUL`-terminated UTF-8 C string.
  ///
  /// - Parameters:
  ///   - span: The span to decode. This span must contain valid UTF8 code
  ///     points followed by a `NUL` code unit. There may be additional valid or
  ///     invalid code units following the `NUL`, which are ignored.
  ///
  /// If the string could not be decoded, this initializer returns `nil`.
  init?(validatingCString span: Span<CChar>) {
    if nil == span.firstIndex(of: 0) {
      return nil
    }
    let result = span.withUnsafeBufferPointer { unsafe String(validatingCString: $0.baseAddress!) }
    guard let result else {
      return nil
    }
    self = result
  }
}
