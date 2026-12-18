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

@available(_iterableAPI, *)
extension UniqueArray where Element: ~Copyable {
  /// Construct a unique array by consuming an existing inline array.
  ///
  /// - Parameters:
  ///   - inlineArray: The inline array to consume.
  init<let count: Int>(consuming inlineArray: consuming InlineArray<count, Element>) {
    self.init(consuming: inlineArray) { $0 }
  }

  /// Construct a unique array by consuming and transforming the elements of an
  /// existing inline array.
  ///
  /// - Parameters:
  /// 	- inlineArray: The inline array to consume.
  ///  	- mapElement: A function to call once per element in `inlineArray`. The
  ///     result of this function is then appended to `self`.
  ///
  /// - Throws: Any error thrown by `mapElement`.
  init<let count: Int, OldElement, E>(consuming inlineArray: consuming InlineArray<count, OldElement>, mappingElementsWith mapElement: (consuming OldElement) throws(E) -> Element) throws(E) where OldElement: ~Copyable {
    // Consume the inline array by moving it to unsafe memory, casting that
    // memory to the element type, and consuming each element individually. This
    // is only feasible because InlineArray's layout exactly matches that of its
    // elements.
    // TODO: adopt some `InlineArray.consumingMap()` API if/when it is added.
    let buffer = UnsafeMutableBufferPointer<InlineArray<count, OldElement>>.allocate(capacity: 1)
    defer {
      buffer.deallocate()
    }
    buffer.initializeElement(at: 0, to: inlineArray)

    self = try buffer.withMemoryRebound(to: OldElement.self) { buffer throws(E) in
      try Self(capacity: count) { output throws(E) in
        for i in buffer.indices {
          let element = buffer.moveElement(from: i)
          try output.append(mapElement(element))
        }
      }
    }
  }
}
