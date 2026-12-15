//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if canImport(CoreTransferable)
public import Testing
public import CoreTransferable

private import Foundation
import UniformTypeIdentifiers

/// A wrapper type representing transferable values that can be attached
/// indirectly.
///
/// You do not need to use this type directly. Instead, initialize an instance
/// of ``Attachment`` using an instance of a type conforming to the [`Transferable`](https://developer.apple.com/documentation/coretransferable/transferable)
/// protocol.
///
/// @Metadata {
///   @Available(Swift, introduced: 6.4)
///   @Available(Xcode, introduced: 27.0)
/// }
@available(_transferableAPI, *)
public struct _AttachableTransferableWrapper<T>: Sendable where T: Transferable & Sendable {
  /// The transferable value.
  private var _transferableValue: T

  /// The content type used to export the transferable value.
  private var _contentType: UTType

  /// The exported form of the transferable value.
  private var _bytes: Data

  nonisolated(nonsending) init(exporting transferableValue: T, as contentType: UTType?) async throws(any Error) {
    let contentType = contentType ?? transferableValue.exportedContentTypes()
      .first { $0.conforms(to: .data) }
    guard let contentType else {
      throw TransferableAttachmentError.suitableContentTypeNotFound
    }

    _transferableValue = transferableValue
    _contentType = contentType
    _bytes = try await transferableValue.exported(as: contentType)
  }
}

// MARK: -

/// @Metadata {
///   @Available(Swift, introduced: 6.4)
///   @Available(Xcode, introduced: 27.0)
/// }
@available(_transferableAPI, *)
extension _AttachableTransferableWrapper: AttachableWrapper {
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.4)
  ///   @Available(Xcode, introduced: 27.0)
  /// }
  public var wrappedValue: T {
    _transferableValue
  }

  /// @Comment {
  ///   This function is considered memory-safe because its implementation
  ///   performs no unsafe operations of its own, though it calls through to
  ///   `body` which may or may not be safe.
  /// }
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.4)
  ///   @Available(Xcode, introduced: 27.0)
  /// }
  @safe
  public func withUnsafeBytes<R>(for attachment: borrowing Attachment<Self>, _ body: (UnsafeRawBufferPointer) throws(any Error) -> R) throws(any Error) -> R {
    unsafe try _bytes.withUnsafeBytes(body)
  }

  /// @Metadata {
  ///   @Available(Swift, introduced: 6.4)
  ///   @Available(Xcode, introduced: 27.0)
  /// }
  public borrowing func preferredName(for attachment: borrowing Attachment<Self>, basedOn suggestedName: String) -> String {
    let baseName = _transferableValue.suggestedFilename ?? suggestedName
    return (baseName as NSString).appendingPathExtension(for: _contentType)
  }
}
#endif
