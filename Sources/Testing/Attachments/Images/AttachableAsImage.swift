//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024–2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if os(anyAppleOS) || os(Windows)
// These platforms support image attachments.
#elseif hasFeature(Embedded)
// Embedded Swift can support image attachments, but the implementation will be
// platform-specific and we cannot automatically provide it.
#elseif !SWT_NO_IMAGE_ATTACHMENTS
#error("Platform-specific misconfiguration: support for image attachments requires a platform-specific implementation")
#endif

/// ## Why can't images directly conform to Attachable?
///
/// Three reasons:
///
/// 1. Several image classes are not marked `Sendable`, which means that as far
///    as Swift is concerned, they cannot be safely passed to Swift Testing's
///    event handler (primarily because `Event` is `Sendable`.) So we would have
///    to eagerly serialize them, which is unnecessarily expensive if we know
///    they're actually concurrency-safe.
/// 2. We would have no place to store metadata such as the encoding quality
///    (although in the future we may introduce a "metadata" associated type to
///    `Attachable` that could store that info.)
/// 3. `Attachable` has a requirement with `Self` in non-parameter, non-return
///    position. As far as Swift is concerned, a non-final class cannot satisfy
///    such a requirement, and all image types we care about are non-final
///    classes. Thus, the compiler will steadfastly refuse to allow non-final
///    classes to conform to the `Attachable` protocol. We could get around this
///    by changing the signature of `withUnsafeBytes()` so that the
///    generic parameter to `Attachment` is not `Self`, but that would defeat
///    much of the purpose of making `Attachment` generic in the first place.
///    (And no, the language does not let us write `where T: Self` anywhere
///    useful.)

/// A protocol describing images that can be converted to instances of
/// [`Attachment`](https://developer.apple.com/documentation/testing/attachment).
///
/// Instances of types conforming to this protocol do not themselves conform to
/// [`Attachable`](https://developer.apple.com/documentation/testing/attachable).
/// Instead, the testing library provides additional initializers on [`Attachment`](https://developer.apple.com/documentation/testing/attachment)
/// that take instances of such types and handle converting them to image data when needed.
///
/// You do not generally need to add your own conformances to this protocol. For
/// a list of types that automatically conform to this protocol, see
/// <doc:Attachments#Attach-images>.
///
/// @Metadata {
///   @Available(Swift, introduced: 6.3)
///   @Available(Xcode, introduced: 26.4)
/// }
#if SWT_NO_IMAGE_ATTACHMENTS
@available(*, unavailable, message: "Image attachments are not available on this platform.")
#endif
@available(_uttypesAPI, *) // For DocC
public protocol AttachableAsImage {
  /// Encode a representation of this image in a given image format.
  ///
  /// - Parameters:
  ///   - imageFormat: The image format to use when encoding this image.
  ///   - body: A function to call. A temporary buffer containing a data
  ///     representation of this instance is passed to it.
  ///
  /// - Returns: Whatever is returned by `body`.
  ///
  /// - Throws: Whatever is thrown by `body`, or any error that prevented the
  ///   creation of the buffer.
  ///
  /// The testing library uses this function when saving an image as an
  /// attachment. The implementation should use `imageFormat` to determine what
  /// encoder to use.
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.3)
  ///   @Available(Xcode, introduced: 26.4)
  /// }
  @available(swift, deprecated: 100000.0, message: "Implement 'span(as:)' instead of 'withUnsafeBytes(as:_:)'.")
  borrowing func withUnsafeBytes<R>(as imageFormat: AttachableImageFormat, _ body: (UnsafeRawBufferPointer) throws(any Error) -> R) throws(any Error) -> R

  /// The type of error that ``span(as:)`` throws if it fails.
  ///
  /// By default, this type equals [`any Error`](https://developer.apple.com/documentation/swift/error).
  /// If ``span(as:)`` does not throw any errors, it equals [`Never`](https://developer.apple.com/documentation/swift/never).
  @available(_spanAPI, *)
  associatedtype AttachableSpanFailure: Error = any Error

  /// Get a span that views a representation of this image in a given image
  /// format.
  ///
  /// - Parameters:
  ///   - imageFormat: The image format to use when encoding this image.
  ///
  /// - Returns: A span viewing memory that represents this instance.
  ///
  /// - Throws: Any error that prevented the creation of the span.
  ///
  /// The testing library uses this function when saving an image as an
  /// attachment. The implementation should use `imageFormat` to determine what
  /// encoder to use.
  @available(_spanAPI, *)
  @_lifetime(borrow self)
  borrowing func span(as imageFormat: AttachableImageFormat) throws(AttachableSpanFailure) -> AttachableSpan

  /// Make a copy of this instance to pass to an attachment.
  ///
  /// - Returns: A copy of `self`, or `self` if no copy is needed.
  ///
  /// The testing library uses this function to take ownership of image
  /// resources that test authors pass to it. If possible, make a copy of or add
  /// a reference to `self`. If this type does not support making copies, return
  /// `self` verbatim.
  ///
  /// The default implementation of this function simply returns `self`.
  ///
  /// This function is not part of the public interface of the testing library.
  /// It may be removed in a future update.
  func _copyAttachableValue() -> Self

  /// Manually deinitialize any resources associated with this image.
  ///
  /// The implementation of this function cleans up any resources (such as
  /// handles or COM objects) associated with this image. The testing library
  /// automatically invokes this function as needed.
  ///
  /// The default implementation of this function does nothing.
  ///
  /// This function is not part of the public interface of the testing library.
  /// It may be removed in a future update.
  func _deinitializeAttachableValue()
}

#if SWT_NO_IMAGE_ATTACHMENTS
@available(*, unavailable, message: "Image attachments are not available on this platform.")
#endif
@available(_uttypesAPI, *) // For DocC
extension AttachableAsImage {
  public func _copyAttachableValue() -> Self {
    self
  }

  public func _deinitializeAttachableValue() {}
}

#if SWT_NO_IMAGE_ATTACHMENTS
@available(*, unavailable, message: "Image attachments are not available on this platform.")
#endif
@available(_spanAPI, *) // For DocC
extension AttachableAsImage {
  @available(_spanAPI, *)
  @export(implementation)
  @_documentation(visibility: private)
  public borrowing func withUnsafeBytes<R>(
    as imageFormat: AttachableImageFormat,
    _ body: (UnsafeRawBufferPointer) throws(any Error) -> R
  ) throws(any Error) -> R {
    let span = try span(as: imageFormat)
    return try span.span.withUnsafeBytes(body)
  }

  @available(_spanAPI, *)
  @available(*, deprecated, message: "Implement 'span(as:)' instead of 'withUnsafeBytes(as:_:)'.")
  @_documentation(visibility: private)
  @_lifetime(borrow self)
  public borrowing func span(as imageFormat: AttachableImageFormat) throws(AttachableSpanFailure) -> AttachableSpan {
    do {
      let bytes = try withUnsafeBytes(as: imageFormat) { ContiguousArray($0) }
      return AttachableSpan(viewing: bytes)
    } catch let error as AttachableSpanFailure {
      throw error
    } catch {
      fatalError("Unexpected error of type '\(type(of: error))' caught when calling '\(Self.self).withUnsafeBytes(as:_:)'.")
    }
  }
}
