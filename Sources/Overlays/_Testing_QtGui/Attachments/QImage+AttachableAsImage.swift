//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if canImport(QtGui)
private import QtCore
public import QtGui

extension QImage: AttachableAsImage {
  public func withUnsafeBytes<R>(as imageFormat: AttachableImageFormat, _ body: (UnsafeRawBufferPointer) throws(any Error) -> R) throws(any Error) -> R {
    var buffer = QBuffer()
    defer {
      extendLifetime(buffer)
    }
    buffer.open(QIODeviceBase.OpenModeFlag.ReadWrite)
    defer {
      buffer.close()
    }

    let format: QByteArray
    switch imageFormat.kind {
    case .png:
      format = QByteArray("png")
    case .jpeg:
      format = QByteArray("jpg")
    case let .systemValue(value):
#if os(anyAppleOS) && canImport(CoreGraphics)
      guard let contentType = value as? UTType,
            let ext = contentType.preferredFilenameExtension else {
        throw ImageAttachmentError.unsupportedImageFormat(imageFormat)
      }
      format = ext.withCString { QByteArray($0) }
#elseif os(Windows)
      guard let clsid = value as? CLSID,
            let ext = AttachableImageFormat.preferredPathExtension(for: clsid) else {
        throw ImageAttachmentError.unsupportedImageFormat(imageFormat)
      }
      format = ext.withCString { QByteArray($0) }
#else
      // TODO: plumb through something here
      _ = value
      throw ImageAttachmentError.unsupportedImageFormat(imageFormat)
#endif
    }

    let imageWriter = QImageWriter(&buffer, format)
    defer {
      extendLifetime(imageWriter)
    }

    if imageWriter.supportsOption(QImageIOHandler.Quality) {
      // NOTE: Qt's documentation only defines the range of the image writer's
      // `quality` property for the JPEG format. SEE: https://doc.qt.io/qt-6/qimagewriter.html#setQuality
      if imageFormat.kind == .jpeg {
        imageWriter.setQuality(CInt(imageFormat.encodingQuality * 100.0))
      }
    }

    guard imageWriter.write(self) else {
      let errorString = (imageWriter.errorString() as QString?)
        .flatMap { $0.toUtf8() }
        .flatMap { String(validatingCString: $0.constData()) }
      throw ImageAttachmentError.imageWritingFailed(imageWriter.error(), errorString)
    }

    let byteArray = unsafe buffer.data()
    defer {
      extendLifetime(byteArray)
    }
    return try body(
      UnsafeRawBufferPointer(
        start: unsafe byteArray.pointee.constData(),
        count: Int(clamping: byteArray.pointee.size())
      )
    )
  }
}
#endif
