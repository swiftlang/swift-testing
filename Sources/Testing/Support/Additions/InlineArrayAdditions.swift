//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

private import _TestingInternals

@available(_inlineArrayAPI, *)
extension InlineArray where Element: ~Copyable {
  /// Map an inline array's elements to new values.
  ///
  /// - Parameters:
  ///  	- transform: A function to call once per element in `self`. The result
  ///     of this function is then used as an element in the resulting inline
  ///     array.
  ///
  /// - Returns: A new inline array whose elements are mapped from those in
  ///   `self`. `self` is consumed in the process.
  ///
  /// - Throws: Any error thrown by `transform`.
  consuming func consumingMap<T, E>(_ transform: (consuming Element) throws(E) -> T) throws(E) -> InlineArray<count, T> where T: ~Copyable {
    // Consume the inline array by moving it to unsafe memory, casting that
    // memory to the element type, and consuming each element individually. This
    // is only feasible because InlineArray's layout exactly matches that of its
    // elements.
    // TODO: adopt stdlib `InlineArray.consumingMap()` API if/when it is added.
    let buffer = UnsafeMutableBufferPointer<InlineArray<count, Element>>.allocate(capacity: 1)
    defer {
      buffer.deallocate()
    }
    buffer.initializeElement(at: 0, to: self)

    return try buffer.withMemoryRebound(to: Element.self) { buffer throws(E) in
      try InlineArray<count, T> { i throws(E) in
        let element = buffer.moveElement(from: i)
        return try transform(element)
      }
    }
  }
}
