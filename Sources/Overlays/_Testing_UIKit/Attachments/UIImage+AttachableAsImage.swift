//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024–2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if os(anyAppleOS) && canImport(UIKit)
public import UIKit
public import _Testing_CoreGraphics

package import ImageIO
#if canImport(UIKitCore_Private)
private import UIKitCore_Private
#endif

/// @Metadata {
///   @Available(Swift, introduced: 6.3)
///   @Available(Xcode, introduced: 26.4)
/// }
@available(_uttypesAPI, *) // For DocC
extension UIImage: AttachableAsImage, AttachableAsCGImage {
  package var attachableCGImage: CGImage {
    get throws(ImageAttachmentError) {
#if canImport(UIKitCore_Private)
      // _UIImageGetCGImageRepresentation() is an internal UIKit function that
      // flattens any (most) UIImage instances to a CGImage. BUG: rdar://155449485
      if let cgImage = _UIImageGetCGImageRepresentation(self)?.takeUnretainedValue() {
        return cgImage
      }
#else
      // NOTE: This API is marked to-be-deprecated so we'll need to eventually
      // switch to UIGraphicsImageRenderer, but that type is not available on
      // watchOS. BUG: rdar://155452406
      UIGraphicsBeginImageContextWithOptions(size, true, scale)
      defer {
        UIGraphicsEndImageContext()
      }
      draw(at: .zero)
      if let cgImage = UIGraphicsGetImageFromCurrentImageContext()?.cgImage {
        return cgImage
      }
#endif
      throw ImageAttachmentError.couldNotCreateCGImage
    }
  }

  package var attachmentOrientation: CGImagePropertyOrientation {
    switch imageOrientation {
    case .up: .up
    case .down: .down
    case .left: .left
    case .right: .right
    case .upMirrored: .upMirrored
    case .downMirrored: .downMirrored
    case .leftMirrored: .leftMirrored
    case .rightMirrored: .rightMirrored
    @unknown default: .up
    }
  }

  package var attachmentScaleFactor: CGFloat {
    scale
  }

  /// @Comment {
  ///   This function is considered memory-safe because its implementation
  ///   performs no unsafe operations of its own, though it calls through to
  ///   `body` which may or may not be safe.
  /// }
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.3)
  ///   @Available(Xcode, introduced: 26.4)
  /// }
  @safe
  public func withUnsafeBytes<R>(as imageFormat: AttachableImageFormat, _ body: (UnsafeRawBufferPointer) throws(any Error) -> R) throws(any Error) -> R {
    try withUnsafeBytesImpl(as: imageFormat, body)
  }
}
#endif
