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

#if !SWT_NO_FOUNDATION
private import Foundation
#endif

/// A type representing a contiguous region of memory containing a serialized
/// representation of a value that conforms to ``Attachable``.
///
/// An instance of ``AttachableSpan`` is a non-owning, non-escaping view into
/// memory. When an instance of ``AttachableSpan`` is created, it inherits the
/// lifetime of the attachable value owning the contiguous memory, ensuring
/// temporal safety and avoiding use-after-free errors. Operations on instances
/// of ``AttachableSpan`` are bounds-checked, ensuring spatial safety and
/// avoiding buffer overflow errors.
@available(_spanAPI, *)
public struct AttachableSpan: ~Escapable {
  /// An enumeration describing the possible kinds of attachable span.
  private enum _Kind: ~Escapable {
    /// The attachable span wraps a plain `Span`.
    case span(Span<UInt8>)

    /// The attachable span wraps a value with a `span` property.
    case spanRepresentable(any SpanRepresentable<UInt8>)
  }

  /// The kind of attachable span.
  private var _kind: _Kind

  /// Construct an instance of this type that views an empty region of memory.
	@inlinable
  @_lifetime(immortal)
  public init() {
    self.init(viewing: Span())
  }

  /// Construct an instance of this type that views the same memory as the given
  /// span.
  ///
  /// - Parameters:
  ///   - span: The span to view.
  ///
  /// The lifetime of the resulting instance of ``AttachableSpan`` equals that
  /// of `span`.
  @_lifetime(copy span)
  public init(viewing span: Span<UInt8>) {
    _kind = .span(span)
  }

  /// Construct an instance of this type that views the same memory as the given
  /// span.
  ///
  /// - Parameters:
  ///   - span: The span to view.
  ///
  /// The lifetime of the resulting instance of ``AttachableSpan`` equals that
  /// of `span`.
  @_lifetime(copy span)
  public init(viewing span: UTF8Span) {
    self.init(viewing: span.span)
  }

  /// An instance of [`Span`](https://developer.apple.com/documentation/swift/span)
  /// that views the same region of memory as this instance of
  /// ``AttachableSpan``.
  public var span: Span<UInt8> {
    @_lifetime(borrow self)
    _read {
      switch _kind {
      case let .span(span):
        yield span
      case let .spanRepresentable(value):
        yield value.span
      }
    }
  }

  /// Call a function and pass a buffer to it that represents the memory this
  /// instance views.
  ///
  /// - Parameters:
  ///   - body: A function to call. A temporary buffer representing the same
  ///     memory as this instance is passed to it.
  ///
  /// - Returns: Whatever is returned by `body`.
  ///
  /// - Throws: Whatever is thrown by `body`.
  @safe @inlinable
  public func withUnsafeBufferPointer<R, E>(_ body: (_ buffer: UnsafeBufferPointer<UInt8>) throws(E) -> R) throws(E) -> R where R: ~Copyable {
    try span.withUnsafeBufferPointer(body)
  }
}

@available(*, unavailable)
extension AttachableSpan: Sendable {}

// MARK: - RawSpan

@available(_spanAPI, *)
extension AttachableSpan {
  /// Construct an instance of this type that views the same memory as the given
  /// span.
  ///
  /// - Parameters:
  ///   - span: The span to view.
  ///
  /// The lifetime of the resulting instance of ``AttachableSpan`` equals that
  /// of `span`.
  @inlinable
  @_lifetime(copy span)
  public init(viewing span: RawSpan) {
    self.init(viewing: Span(viewing: span))
  }

  /// An instance of [`RawSpan`](https://developer.apple.com/documentation/swift/rawspan)
  /// that views the same region of memory as this instance of
  /// ``AttachableSpan``.
  public var bytes: RawSpan {
    @inlinable
    @_lifetime(borrow self)
    _read {
      yield span.bytes
    }
  }

  /// Call a function and pass a buffer to it that represents the memory this
  /// instance views.
  ///
  /// - Parameters:
  ///   - body: A function to call. A temporary buffer representing the same
  ///     memory as this instance is passed to it.
  ///
  /// - Returns: Whatever is returned by `body`.
  ///
  /// - Throws: Whatever is thrown by `body`.
  @safe @inlinable
  public func withUnsafeBytes<R, E>(_ body: (_ buffer: UnsafeRawBufferPointer) throws(E) -> R) throws(E) -> R where R: ~Copyable {
    try span.withUnsafeBytes(body)
  }
}

// MARK: - Conveniences

@available(_spanAPI, *)
extension AttachableSpan {
  /// Construct an instance of this type that views the given collection's
  /// underlying contiguous memory.
  ///
  /// - Parameters:
  ///   - bytes: The collection to view.
  ///
  /// If `bytes` is an instance of a collection type known to have contiguous
  /// storage, this initializer views that collection's contiguous storage
  /// directly. Otherwise, this initializer makes a copy of `bytes` and provides
  /// a view into the copy instead.
  @_lifetime(immortal)
  public init(viewing bytes: some Collection<UInt8>) {
#if !hasFeature(Embedded)
    if let bytes = bytes as? any SpanRepresentable<UInt8> {
      _kind = .spanRepresentable(bytes)
    } else {
      _kind = .spanRepresentable(ContiguousArray(bytes))
    }
#else
    _kind = .spanRepresentable(ContiguousArray(bytes))
#endif
  }

    /// Construct an instance of this type that views the given inline array's
  /// underlying contiguous memory.
  ///
  /// - Parameters:
  ///   - bytes: The inline array to view.
  ///
  /// This initializer views the contiguous storage of `bytes` directly.
  @_lifetime(immortal)
  public init<let count: Int>(viewing bytes: InlineArray<count, UInt8>) {
    _kind = .spanRepresentable(bytes)
  }

  /// Construct an instance of this type that views the given collection's
  /// underlying contiguous memory.
  ///
  /// - Parameters:
  ///   - bytes: The collection to view.
  ///
  /// This initializer views the contiguous storage of `bytes` directly.
  @_lifetime(immortal)
  init(viewing bytes: some Collection<UInt8> & SpanRepresentable<UInt8>) {
    _kind = .spanRepresentable(bytes)
  }
}

// MARK: - Collection viewing

/// A protocol that describes a type we know has a `span` property.
///
/// This protocol is not part of the public interface of the testing library.
@available(_spanAPI, *)
protocol SpanRepresentable<Element> {
  /// An element of the type and of the span.
  associatedtype Element

  /// A span representing the elements of this instance.
  var span: Span<Element> { @_lifetime(borrow self) borrowing get }
}

@available(_spanAPI, *)
extension Array: SpanRepresentable {}

@available(_spanAPI, *)
extension ArraySlice: SpanRepresentable {}

@available(_spanAPI, *)
extension ContiguousArray: SpanRepresentable {}

@available(_spanAPI, *)
extension String.UTF8View: SpanRepresentable {}

@available(_spanAPI, *)
extension Substring.UTF8View: SpanRepresentable {}

#if !SWT_NO_FOUNDATION
@available(_spanAPI, *)
extension Data: SpanRepresentable {}
#endif

@available(_spanAPI, *)
extension InlineArray: SpanRepresentable {}
