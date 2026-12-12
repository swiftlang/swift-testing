//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if os(Windows)
package import WinSDK

/// @Metadata {
///   @Available(Swift, introduced: 6.3)
///   @Available(Xcode, introduced: 26.4)
/// }
extension UnsafeMutablePointer: AttachableAsImage, AttachableAsIWICBitmapSource where Pointee: _AttachableByAddressAsIWICBitmapSource {
  package func copyAttachableIWICBitmapSource(using factory: UnsafeMutablePointer<IWICImagingFactory>) throws(any Error) -> UnsafeMutablePointer<IWICBitmapSource> {
    try Pointee._copyAttachableIWICBitmapSource(from: self, using: factory)
  }

  public func withUnsafeBytes<R>(as imageFormat: AttachableImageFormat, _ body: (UnsafeRawBufferPointer) throws(any Error) -> R) throws(any Error) -> R {
    try withUnsafeBytesImpl(as: imageFormat, body)
  }

  @_lifetime(borrow self)
    public borrowing func span(as imageFormat: AttachableImageFormat) throws(any Error) -> AttachableSpan {
    try spanImpl(as: imageFormat)
  }

  public func _copyAttachableValue() -> Self {
    Pointee._copyAttachableValue(at: self)
  }

  public func _deinitializeAttachableValue() {
    Pointee._deinitializeAttachableValue(at: self)
  }
}
#endif
