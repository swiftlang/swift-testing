//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if os(anyAppleOS) && canImport(CoreGraphics)
// The CoreGraphics overlay handles this implementation.
#elseif os(Windows)
// The WinSDK overlay handles this implementation.
#elseif canImport(QtGui)
private import QtGui

extension _AttachableImageWrapper: Attachable, AttachableWrapper where Image: AttachableAsImage {
  /// Get the image format to use when encoding an image.
  ///
  /// - Parameters:
  ///   - preferredName: The preferred name of the image for which a type is
  ///     needed.
  ///
  /// - Returns: An instance of ``AttachableImageFormat`` referring to a
  ///   concrete image type.
  ///
  /// This function is not part of the public interface of the testing library.
  package func imageFormat(forPreferredName preferredName: String) -> AttachableImageFormat {
    if let imageFormat {
      // The developer explicitly specified a type.
      return imageFormat
    }

    // TODO: check path extension

    let encodingQuality = imageFormat?.encodingQuality ?? 1.0
    return encodingQuality < 1.0 ? .jpeg : .png
  }

  public func withUnsafeBytes<R>(for attachment: borrowing Attachment<_AttachableImageWrapper>, _ body: (UnsafeRawBufferPointer) throws(any Error) -> R) throws(any Error) -> R {
    let imageFormat = imageFormat(forPreferredName: attachment.preferredName)
    return try wrappedValue.withUnsafeBytes(as: imageFormat, body)
  }

  public borrowing func preferredName(for attachment: borrowing Attachment<_AttachableImageWrapper>, basedOn suggestedName: String) -> String {
    // TODO: append correct path extension
    return suggestedName
  }
}
#endif
