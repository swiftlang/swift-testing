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
@_spi(ForToolsIntegrationOnly) public import Testing
public import Foundation

#if !hasFeature(Embedded)
// This implementation is necessary to let the compiler disambiguate when a type
// conforms to both Encodable and NSSecureCoding. It is hidden from the DocC
// compiler because it appears redundant next to the other two implementations
// (which explicitly document what happens when a type conforms to both
// protocols.)

/// @Metadata {
///   @Available(Swift, introduced: 6.2)
///   @Available(Xcode, introduced: 26.0)
/// }
@available(swift, deprecated: 100000.0, message: "Use 'Attachment.init(encoding:as:named:sourceLocation:)' instead.")
extension Attachable where Self: Encodable & NSSecureCoding {
  @available(swift, deprecated: 100000.0)
  @_documentation(visibility: private)
  public func withUnsafeBytes<R>(for attachment: borrowing Attachment<Self>, _ body: (UnsafeRawBufferPointer) throws(any Error) -> R) throws(any Error) -> R {
    let attachment = try Attachment(encoding: self, as: nil as AttachableEncodingFormat?, named: attachment.preferredName, sourceLocation: attachment.sourceLocation)
    return try attachment.withUnsafeBytes(body)
  }

  @available(_spanAPI, *)
  @_documentation(visibility: private)
  @_lifetime(immortal)
  public borrowing func span(for attachment: borrowing Attachment<Self>) throws(any Error) -> AttachableSpan {
    let attachment = try Attachment(encoding: copy self, as: nil as AttachableEncodingFormat?, named: attachment.preferredName, sourceLocation: attachment.sourceLocation)
    let wrapper = attachment.attachableValue as _AttachableEncodableWrapper
    return try wrapper.span(for: attachment)
  }
}
#endif
#endif
