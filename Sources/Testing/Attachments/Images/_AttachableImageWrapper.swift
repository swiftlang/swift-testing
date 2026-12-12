//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

/// A wrapper type for images that can be indirectly attached to a test.
#if SWT_NO_IMAGE_ATTACHMENTS
@available(*, unavailable, message: "Image attachments are not available on this platform.")
#endif
public final class _AttachableImageWrapper<Image>: Sendable where Image: AttachableAsImage {
  /// The underlying image.
  public nonisolated(unsafe) let wrappedValue: Image

  /// The image format to use when encoding the represented image.
  package let imageFormat: AttachableImageFormat?

  init(image: Image, imageFormat: AttachableImageFormat?) {
    self.wrappedValue = image._copyAttachableValue()
    self.imageFormat = imageFormat
  }

  deinit {
    wrappedValue._deinitializeAttachableValue()
  }

  /// Get a span that views a representation of the wrapped image in a given
  /// image format.
  ///
  /// - Parameters:
  ///   - imageFormat: The image format to use when encoding this instance's
  ///     wrapped image.
  ///
  /// - Returns: A span viewing memory that represents this instance's wrapped
  ///   image.
  ///
  /// - Throws: Any error that prevented the creation of the span.
  ///
  /// The testing library uses this function when saving an image as an
  /// attachment. The implementation should use `imageFormat` to determine what
  /// encoder to use.
  @available(_spanAPI, *)
  @_lifetime(borrow self)
  package func span(as imageFormat: AttachableImageFormat) throws(Image.AttachableSpanFailure) -> AttachableSpan {
    // The compiler cannot see that the lifetime of `wrappedValue` is bound to
    // that of `self`, so we must use `_overrideLifetime()` to show it.
    let wrappedValue = wrappedValue
    return unsafe try _overrideLifetime(wrappedValue.span(as: imageFormat), borrowing: self)
  }
}
