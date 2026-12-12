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
  /// The value that owns the underlying span, if any.
  private var _owner: Any

  /// An enumeration describing the possible kinds of attachable span.
  private enum _Kind: ~Escapable {
    /// The attachable span wraps a plain `Span`.
    case span(Span<UInt8>)

    /// The attachable span wraps a `UTF8Span`.
    case utf8Span(UTF8Span)

    case closure(_ makeSpan: @_lifetime(borrow owner) (_ owner: borrowing Any) -> Span<UInt8>)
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
    _owner = ()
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
    _owner = ()
    _kind = .utf8Span(span)
  }

  /// Construct an instance of this type that dynamically asks `owner` to
  /// construct an instance of `Span` upon request.
  ///
  /// - Parameters:
  ///   - owner: The owner of the memory that `span` views.
  ///   - makeSpan: A function to which `owner` is passed that returns a span
  ///     based on `owner`.
  ///
  /// The resulting instance of ``AttachableSpan`` takes ownership of `owner`,
  /// whose type must conform to `Escapable`, so its lifetime is unbounded.
  @_lifetime(immortal)
  package init<T>(owner: consuming T, makingSpanWith makeSpan: @escaping @_lifetime(borrow owner) (_ owner: borrowing T) -> Span<UInt8>) where T: Escapable {
    _owner = owner
    _kind = .closure { owner in
      guard owner is T else {
        preconditionFailure("Attempted to get a span for 'AttachableSpan' dynamically, but it was an instance of an unexpected type. \(fileABugMessage)")
      }

      // The compiler cannot see that the lifetime of `owner as! T` is equal to
      // that of `owner`, so we must use `_overrideLifetime()` to show it.
			let ownerAlias = owner as! T
      return unsafe _overrideLifetime(makeSpan(ownerAlias), borrowing: owner)
    }
  }

  /// An instance of [`Span`](https://developer.apple.com/documentation/swift/span)
  /// that views the same region of memory as this instance of
  /// ``AttachableSpan``.
  public var span: Span<UInt8> {
    @_lifetime(borrow self)
    borrowing get {
      switch _kind {
      case let .span(span):
        return span
      case let .utf8Span(span):
        return span.span
      case let .closure(makeSpan):
        return makeSpan(_owner)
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
    borrowing get {
      span.bytes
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
    // TODO: adopt some sort of `SpannableCollection` protocol here if the stdlib adds one
    if let bytes = bytes as? [UInt8] {
      self.init(owner: bytes) { $0.span }
    } else if let bytes = bytes as? ArraySlice<UInt8> {
      self.init(owner: bytes) { $0.span }
    } else if let bytes = bytes as? ContiguousArray<UInt8> {
      self.init(owner: bytes) { $0.span }
    } else if let bytes = bytes as? String.UTF8View {
      self.init(owner: bytes) { bytes in
        // BUG: rdar://NNNNNNNNNN
        unsafe _overrideLifetime(bytes.span, copying: ())
      }
    } else if let bytes = bytes as? Substring.UTF8View {
      self.init(owner: bytes) { bytes in
        // BUG: rdar://NNNNNNNNNN
        unsafe _overrideLifetime(bytes.span, copying: ())
      }
    } else {
#if !SWT_NO_FOUNDATION
      if let bytes = bytes as? Data {
        self.init(owner: bytes) { bytes in
          // BUG: rdar://NNNNNNNNNN
          // BUG: the compiler does not see the lifetime of Data.span as bound
          // to the Data instance even though it is declared the same way as
          // Array.span etc.
          unsafe _overrideLifetime(bytes.span, copying: ())
        }
        return
      }
#endif
      // Make a deep copy of the collection, which we'll then take ownership of.
      let bytes = ContiguousArray(bytes)
      self.init(owner: bytes) { $0.span }
    }
  }

  /// Construct an instance of this type that views the given array's underlying
  /// contiguous memory.
  ///
  /// - Parameters:
  ///   - bytes: The array to view.
  @_lifetime(immortal)
  public init<let count: Int>(viewing bytes: InlineArray<count, UInt8>) {
    self.init(owner: bytes) { $0.span }
  }
}
