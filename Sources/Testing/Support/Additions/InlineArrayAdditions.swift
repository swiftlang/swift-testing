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
    // elements. We move `self` into an optional first so the compiler is
    // satisfied that we're not leaving it uninitialized in the closure.
    var inlineArray: Self? = self
    return try withUnsafeTemporaryAllocation(of: Self.self, capacity: 1) { buffer throws(E) in
      unsafe buffer.initializeElement(at: 0, to: inlineArray.take()!)

      // Map elements one by one. If one throws an error, manually deinitialize
      // every element after it, then rethrow; the InlineArray initializer must
      // deinitialize any previously-initialized elements.
      return unsafe try buffer.withMemoryRebound(to: Element.self) { buffer throws(E) in
        try InlineArray<count, T> { output throws(E) in
          for i in 0 ..< buffer.count {
            let element = unsafe buffer.moveElement(from: i)
            do throws(E) {
              try output.append(transform(element))
            } catch {
              unsafe buffer.extracting((i + 1)...).deinitialize()
              throw error
            }
          }
        }
      }
    }
  }
}
