//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024–2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if !SWT_NO_FOUNDATION && !SWT_NO_CODABLE
public import Testing
import Foundation
#if canImport(Combine)
import Combine
#endif

/// A wrapper type representing values that can be attached using their
/// conformances to the `Encodable` protocol.
///
/// You do not need to use this type directly. Instead, initialize an instance
/// of ``Attachment`` using the encodable value.
public struct _AttachableEncodableWrapper<T> where T: Encodable {
  /// The underlying encodable value.
  private var _encodableValue: T

  /// The encoding format used when encoding the value.
  private var _encodingFormat: AttachableEncodingFormat?

  /// A function that encodes `_encodableValue` and passes its encoded form to
  /// another function, `body`.
  ///
  /// This function provides the implementation of ``withBytes(for:_:)``. We
  /// must pass `encodableValue` as an existential box instead of an instance of
  /// `T` because otherwise `_encode` captures a reference to the generic type
  /// `T` which is not guaranteed to conform to `SendableMetatype`.
  private var _encode: @Sendable (_ encodableValue: any Encodable) throws(any Error) -> any ContiguousBytes

#if canImport(Combine)
  /// Initialize an instance of this type representing a given encodable value
  /// and encoding it using the given encoder.
  ///
  /// - Parameters:
  ///   - encodableValue: The value to encode and attach.
  ///   - encoder: The encoder to use.
  init<E>(encoding encodableValue: T, using encoder: E) where E: TopLevelEncoder & Sendable, E.Output: ContiguousBytes {
    _encodableValue = encodableValue
    if let plistEncoder = encoder as? PropertyListEncoder {
      _encodingFormat = .propertyListFormat(plistEncoder.outputFormat)
    } else if encoder is JSONEncoder {
      _encodingFormat = .json
    }
    _encode = { encodableValue in
      try encoder.encode(encodableValue)
    }
  }
#else
  init<E>(encoding encodableValue: T, using encoder: E) where E: PropertyListEncoder & Sendable {
    _encodableValue = encodableValue
    _encodingFormat = .propertyListFormat(encoder.outputFormat)
    _encode = { encodableValue in
      try encoder.encode(encodableValue)
    }
  }

  init<E>(encoding encodableValue: T, using encoder: E) where E: JSONEncoder & Sendable {
    _encodableValue = encodableValue
    _encodingFormat = .json
    _encode = { encodableValue in
      try encoder.encode(encodableValue)
    }
  }
#endif
}

extension _AttachableEncodableWrapper: Sendable where T: Sendable {}

// MARK: -

extension _AttachableEncodableWrapper: AttachableWrapper {
  public var wrappedValue: T {
    _encodableValue
  }

  public func withUnsafeBytes<R>(for attachment: borrowing Attachment<_AttachableEncodableWrapper>, _ body: (UnsafeRawBufferPointer) throws(any Error) -> R) throws(any Error) -> R {
    let buffer = try _encode(_encodableValue)
    return try buffer.withUnsafeBytes(body)
  }

  @available(_spanAPI, *)
  @_lifetime(immortal)
  public borrowing func span(for attachment: borrowing Attachment<Self>) throws(any Error) -> AttachableSpan {
    let buffer = try _encode(_encodableValue)

    // JSONEncoder and PropertyListEncoder both produce Data, which can directly
    // produce an AttachableSpan for us. Other ContiguousBytes-conforming types
    // (if any apply!) may or may not have a `span` property and must be copied.
    if let buffer = buffer as? Data {
      return AttachableSpan(viewing: buffer)
    }
#if !hasFeature(Embedded)
    if let buffer = buffer as? any Collection<UInt8> {
      return AttachableSpan(viewing: buffer)
    }
#endif
    let bufferCopy = buffer.withUnsafeBytes { ContiguousArray($0) }
    return AttachableSpan(viewing: bufferCopy)
  }

  public borrowing func preferredName(for attachment: borrowing Attachment<_AttachableEncodableWrapper>, basedOn suggestedName: String) -> String {
    guard let encodingFormat = _encodingFormat else {
      return suggestedName
    }
    return encodingFormat.preferredName(basedOn: suggestedName)
  }
}
#endif
