//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023–2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

@testable @_spi(Experimental) @_spi(ForToolsIntegrationOnly) import Testing
private import _TestingInternals
#if canImport(AppKit) && canImport(_Testing_AppKit)
import AppKit
import _Testing_AppKit
#endif
#if !SWT_NO_FOUNDATION && canImport(_Testing_Foundation)
import Foundation
@_spi(Experimental) import _Testing_Foundation
#endif
#if canImport(CoreGraphics) && canImport(_Testing_CoreGraphics)
import CoreGraphics
@_spi(Experimental) import _Testing_CoreGraphics
#endif
#if canImport(CoreImage) && canImport(_Testing_CoreImage)
import CoreImage
import _Testing_CoreImage
#endif
#if canImport(CoreTransferable) && canImport(_Testing_CoreTransferable)
import CoreTransferable
@_spi(Experimental) import _Testing_CoreTransferable
#endif
#if canImport(UIKit) && canImport(_Testing_UIKit)
import UIKit
import _Testing_UIKit
#endif
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif
#if canImport(WinSDK) && canImport(_Testing_WinSDK)
import WinSDK
@testable @_spi(Experimental) import _Testing_WinSDK
#endif

@Suite("Attachment Tests")
struct AttachmentTests {
  @Test func saveValue() {
    let attachableValue = MyAttachable(string: "<!doctype html>")
    let attachment = Attachment(attachableValue, named: "AttachmentTests.saveValue.html")
    Attachment.record(attachment)
  }

  @Test func description() {
    let attachableValue = MySendableAttachable(string: "<!doctype html>")
    let attachment = Attachment(attachableValue, named: "AttachmentTests.saveValue.html")
    #expect(String(describing: attachment).contains(#""\#(attachment.preferredName)""#))
    #expect(attachment.description.contains("MySendableAttachable("))
  }

  @Test func moveOnlyDescription() {
    let attachableValue = MyAttachable(string: "<!doctype html>")
    let attachment = Attachment(attachableValue, named: "AttachmentTests.saveValue.html")
    #expect(attachment.description.contains(#""\#(attachment.preferredName)""#))
    #expect(attachment.description.contains("'MyAttachable'"))
  }

  @Test func preferredNameOfStringAttachment() {
    let attachment1 = Attachment("", named: "abc123")
    #expect(attachment1.preferredName == "abc123.txt")

    let attachment2 = Attachment("", named: "abc123.html")
    #expect(attachment2.preferredName == "abc123.html")
  }

#if !SWT_NO_FILE_IO
  func compare(_ attachableValue: borrowing MySendableAttachable, toContentsOfFileAtPath filePath: String) throws {
    let file = try Testing.FileHandle(forReadingAtPath: filePath)
    let bytes = try file.readToEnd()

    let decodedValue = if #available(macOS 15.0, iOS 18.0, watchOS 11.0, tvOS 18.0, visionOS 2.0, *) {
      try #require(String(validating: bytes, as: UTF8.self))
    } else {
      String(decoding: bytes, as: UTF8.self)
    }
    #expect(decodedValue == attachableValue.string)
  }

  @Test func writeAttachment() throws {
    let attachableValue = MySendableAttachable(string: "<!doctype html>")
    let attachment = Attachment(attachableValue, named: "loremipsum.html")

    // Write the attachment to disk, then read it back.
    let filePath = try attachment.write(toFileInDirectoryAtPath: temporaryDirectory())
    defer {
      remove(filePath)
    }
    try compare(attachableValue, toContentsOfFileAtPath: filePath)
  }

  @Test func writeAttachmentWithNameConflict() throws {
    // A sequence of suffixes that are guaranteed to cause conflict.
    let randomBaseValue = UInt64.random(in: 0 ..< (.max - 10))
    var suffixes = (randomBaseValue ..< randomBaseValue + 10).lazy
      .flatMap { [$0, $0, $0] }
      .map { String($0, radix: 36) }
      .makeIterator()
    let baseFileName = "\(UInt64.random(in: 0 ..< .max))loremipsum.html"
    var createdFilePaths = [String]()
    defer {
      for filePath in createdFilePaths {
        remove(filePath)
      }
    }

    for i in 0 ..< 5 {
      let attachableValue = MySendableAttachable(string: "<!doctype html>\(i)")
      let attachment = Attachment(attachableValue, named: baseFileName)

      // Write the attachment to disk, then read it back.
      let filePath = try attachment.write(toFileInDirectoryAtPath: temporaryDirectory(), appending: suffixes.next()!)
      createdFilePaths.append(filePath)
      let filePathComponents = filePath.split { $0 == "/" || $0 == #"\"# }
      let fileName = try #require(filePathComponents.last)
      if i == 0 {
        #expect(fileName == baseFileName)
      } else {
        #expect(fileName != baseFileName)
      }
      try compare(attachableValue, toContentsOfFileAtPath: filePath)
    }
  }

  @Test func writeAttachmentWithMultiplePathExtensions() throws {
    let attachableValue = MySendableAttachable(string: "<!doctype html>")
    let attachment = Attachment(attachableValue, named: "loremipsum.tgz.gif.jpeg.html")

    // Write the attachment to disk once to ensure the original filename is not
    // available and we add a suffix.
    let originalFilePath = try attachment.write(toFileInDirectoryAtPath: temporaryDirectory())
    defer {
      remove(originalFilePath)
    }

    // Write the attachment to disk, then read it back.
    let suffix = String(UInt64.random(in: 0 ..< .max), radix: 36)
    let filePath = try attachment.write(toFileInDirectoryAtPath: temporaryDirectory(), appending: suffix)
    defer {
      remove(filePath)
    }
    let filePathComponents = filePath.split { $0 == "/" || $0 == #"\"# }
    let fileName = try #require(filePathComponents.last)
    #expect(fileName == "loremipsum-\(suffix).tgz.gif.jpeg.html")
    try compare(attachableValue, toContentsOfFileAtPath: filePath)
  }

#if os(Windows)
  static let maximumNameCount = Int(_MAX_FNAME)
#else
  static let maximumNameCount = Int(NAME_MAX)
#endif

  @Test(arguments: [
    #"/\:"#,
    String(repeating: "a", count: maximumNameCount),
    String(repeating: "a", count: maximumNameCount + 1),
    String(repeating: "a", count: maximumNameCount + 2),
    ".",
    "..",
    "...",
  ]) func writeAttachmentWithBadName(name: String) throws {
    let attachableValue = MySendableAttachable(string: "<!doctype html>")
    let attachment = Attachment(attachableValue, named: name)

    // Write the attachment to disk, then read it back.
    let filePath = try attachment.write(toFileInDirectoryAtPath: temporaryDirectory())
    defer {
      remove(filePath)
    }
    try compare(attachableValue, toContentsOfFileAtPath: filePath)
  }

  @Test func writeAttachmentWithEmptyPreferredName() throws {
    struct MyAttachableWithEmptyName: Attachable, Sendable {
      var string: String

      func withUnsafeBytes<R>(for attachment: borrowing Attachment<Self>, _ body: (UnsafeRawBufferPointer) throws -> R) throws -> R {
        try Array(string.utf8).withUnsafeBytes(body)
      }

      @available(_spanAPI, *)
      @_lifetime(borrow self)
      func span(for attachment: borrowing Attachment<Self>) -> AttachableSpan {
        AttachableSpan(viewing: string.utf8Span)
      }

      func preferredName(for attachment: borrowing Attachment<Self>, basedOn suggestedName: String) -> String {
        ""
      }
    }
    let string = "<!doctype html>"
    let attachment = Attachment(MyAttachableWithEmptyName(string: string))

    let filePath = try attachment.write(toFileInDirectoryAtPath: temporaryDirectory())
    defer {
      remove(filePath)
    }
    let file = try Testing.FileHandle(forReadingAtPath: filePath)
    #expect(try file.readToEnd() == Array(string.utf8))
  }

  @Test func fileSystemPathIsSetAfterWritingViaEventHandler() async throws {
    let attachableValue = MySendableAttachable(string: "<!doctype html>")
    try await confirmation("Attachment detected") { valueAttached in
      var configuration = Configuration()
      configuration.attachmentsPath = try temporaryDirectory()
      configuration.eventHandler = { event, _ in
        guard case let .valueAttached(attachment) = event.kind else {
          return
        }
        valueAttached()

        #expect(throws: Never.self) {
          let filePath = try #require(attachment.fileSystemPath)
          defer {
            remove(filePath)
          }
          try compare(attachableValue, toContentsOfFileAtPath: filePath)
        }
      }

      await Test {
        let attachment = Attachment(attachableValue, named: "loremipsum.html")
        Attachment.record(attachment)
      }.run(configuration: configuration)
    }
  }
#endif

#if !SWT_NO_FILE_CLONING
  @Test func cloneAttachment() async throws {
    struct MyFileClonable: Attachable, FileClonable {
      var withUnsafeBytesOrSpanCalled: Confirmation

      func withUnsafeBytes<R>(for attachment: borrowing Attachment<Self>, _ body: (UnsafeRawBufferPointer) throws -> R) throws -> R {
        withUnsafeBytesOrSpanCalled()
        return try Array<UInt8>().withUnsafeBytes(body)
      }

      @available(_spanAPI, *)
      @_lifetime(borrow self)
      func span(for attachment: borrowing Attachment<Self>) throws(any Error) -> AttachableSpan {
        withUnsafeBytesOrSpanCalled()
        return AttachableSpan(viewing: [])
      }

      var cloneCalled: Confirmation

      func clone(toFileAtPath filePath: String) -> Bool {
        cloneCalled()
        return true // don't actually write anything
      }
    }

    try await confirmation("withUnsafeBytes(for:_:) or span(for:) called", expectedCount: 0) { withUnsafeBytesOrSpanCalled in
      try await confirmation("clone(toFileAtPath:) called") { cloneCalled in
        let attachableValue = MyFileClonable(withUnsafeBytesOrSpanCalled: withUnsafeBytesOrSpanCalled, cloneCalled: cloneCalled)
        _ = try Attachment(attachableValue).write(toFileInDirectoryAtPath: "/not/real/directory/")
      }
    }
  }
#endif

  @Test func attachValue() async {
    await confirmation("Attachment detected", expectedCount: 2) { valueAttached in
      var configuration = Configuration()
      configuration.eventHandler = { event, _ in
        guard case let .valueAttached(attachment) = event.kind else {
          return
        }

        #expect(attachment.sourceLocation.fileID == #fileID)
        valueAttached()
      }

      await Test {
        let attachableValue1 = MyAttachable(string: "<!doctype html>")
        Attachment.record(attachableValue1)
        let attachableValue2 = MyAttachable(string: "<!doctype html>")
        Attachment.record(Attachment(attachableValue2))
      }.run(configuration: configuration)
    }
  }

  @Test func attachSendableValue() async {
    await confirmation("Attachment detected", expectedCount: 2) { valueAttached in
      var configuration = Configuration()
      configuration.eventHandler = { event, _ in
        guard case let .valueAttached(attachment) = event.kind else {
          return
        }

        #expect((attachment.attachableValue as Any) is AnyAttachable.Wrapped)
        #expect(attachment.sourceLocation.fileID == #fileID)
        valueAttached()
      }

      await Test {
        let attachableValue = MySendableAttachable(string: "<!doctype html>")
        Attachment.record(attachableValue)
        Attachment.record(Attachment(attachableValue))
      }.run(configuration: configuration)
    }
  }

  @Test func issueRecordedWhenAttachingNonSendableValueThatThrows() async {
    await confirmation("Attachment detected", expectedCount: 0) { valueAttached in
      await confirmation("Issue recorded") { issueRecorded in
        var configuration = Configuration()
        configuration.eventHandler = { event, _ in
          if case let .valueAttached(attachment) = event.kind {
            #expect(attachment.sourceLocation.fileID == #fileID)
            valueAttached()
          } else if case let .issueRecorded(issue) = event.kind,
                    case let .valueAttachmentFailed(error) = issue.kind,
                    issue.severity == .warning,
                    error is MyError {
            #expect(issue.sourceLocation?.fileID == #fileID)
            issueRecorded()
          }
        }

        await Test {
          var attachableValue = MyAttachable(string: "<!doctype html>")
          attachableValue.errorToThrow = MyError()
          Attachment.record(Attachment(attachableValue, named: "loremipsum"))
        }.run(configuration: configuration)
      }
    }
  }

#if !SWT_NO_FOUNDATION && canImport(_Testing_Foundation)
#if !SWT_NO_FILE_IO
  @Test func attachContentsOfFileURL() async throws {
    let data = try #require("<!doctype html>".data(using: .utf8))
    let temporaryFileName = "\(UUID().uuidString).html"
    let temporaryPath = try appendPathComponent(temporaryFileName, to: temporaryDirectory())
    let temporaryURL = URL(fileURLWithPath: temporaryPath, isDirectory: false)
    try data.write(to: temporaryURL)
    defer {
      try? FileManager.default.removeItem(at: temporaryURL)
    }

    try await confirmation("Attachment detected") { valueAttached in
      var configuration = Configuration()
      configuration.eventHandler = { event, _ in
        switch event.kind {
        case let .issueRecorded(issue):
          issue.record()
        case let .valueAttached(attachment):
          #expect(attachment.preferredName == temporaryFileName)
          #expect(throws: Never.self) {
            try attachment.withUnsafeBytes { buffer in
              #expect(buffer.count == data.count)
            }
          }
          valueAttached()
        default:
          break
        }
      }
      configuration.attachmentsPath = try temporaryDirectory()

      await Test {
        let attachment = try await Attachment(contentsOf: temporaryURL)
        Attachment.record(attachment)
      }.run(configuration: configuration)
    }
  }

#if !SWT_NO_PROCESS_SPAWNING
  @Test func attachContentsOfDirectoryURL() async throws {
    let temporaryDirectoryName = UUID().uuidString
    let temporaryPath = try appendPathComponent(temporaryDirectoryName, to: temporaryDirectory())
    let temporaryURL = URL(fileURLWithPath: temporaryPath, isDirectory: false)
    try FileManager.default.createDirectory(at: temporaryURL, withIntermediateDirectories: true)

    let fileData = try #require("Hello world".data(using: .utf8))
    try fileData.write(to: temporaryURL.appendingPathComponent("loremipsum.txt"), options: [.atomic])

    try await confirmation("Attachment detected") { valueAttached in
      var configuration = Configuration()
      configuration.eventHandler = { event, _ in
        switch event.kind {
        case let .issueRecorded(issue):
          issue.record()
        case let .valueAttached(attachment):
          #expect(attachment.preferredName == "\(temporaryDirectoryName).zip")
          #expect(throws: Never.self) {
            try attachment.withUnsafeBytes { buffer in
              #expect(buffer.count > 32)
              #expect(buffer[0] == UInt8(ascii: "P"))
              #expect(buffer[1] == UInt8(ascii: "K"))
              #expect(buffer.contains("loremipsum.txt".utf8))
            }
          }
          valueAttached()
        default:
          break
        }
      }
      configuration.attachmentsPath = try temporaryDirectory()

      await Test {
        let attachment = try await Attachment(contentsOf: temporaryURL)
        Attachment.record(attachment)
      }.run(configuration: configuration)
    }
  }
#endif

  @Test func attachUnsupportedContentsOfURL() async throws {
    let url = try #require(URL(string: "https://www.example.com"))
    await #expect(throws: CocoaError.self) {
      _ = try await Attachment(contentsOf: url)
    }
  }
#endif

#if !SWT_NO_CODABLE
  struct CodableAttachmentArguments: Sendable, CustomTestArgumentEncodable, CustomTestStringConvertible {
    var forSecureCoding: Bool
    var pathExtension: String?
    var firstCharacter: Character
    var decode: @Sendable (Data) throws -> String

    @Sendable static func decodeWithJSONDecoder(_ data: Data) throws -> String {
      try JSONDecoder().decode(MyCodableAttachable.self, from: data).string
    }

    @Sendable static func decodeWithPropertyListDecoder(_ data: Data) throws -> String {
      try PropertyListDecoder().decode(MyCodableAttachable.self, from: data).string
    }

    @Sendable static func decodeWithNSKeyedUnarchiver(_ data: Data) throws -> String {
      let result = try NSKeyedUnarchiver.unarchivedObject(ofClass: MySecureCodingAttachable.self, from: data)
      return try #require(result).string
    }

    static func all() -> [Self] {
      var result = [Self]()

      for forSecureCoding in [false, true] {
        let decode = forSecureCoding ? decodeWithNSKeyedUnarchiver : decodeWithPropertyListDecoder
        result += [
          Self(
            forSecureCoding: forSecureCoding,
            firstCharacter: forSecureCoding ? "b" : "{",
            decode: forSecureCoding ? decodeWithNSKeyedUnarchiver : decodeWithJSONDecoder
          )
        ]

        result += [
          Self(forSecureCoding: forSecureCoding, pathExtension: "xml", firstCharacter: "<", decode: decode),
          Self(forSecureCoding: forSecureCoding, pathExtension: "plist", firstCharacter: "b", decode: decode),
        ]

        if !forSecureCoding {
          result += [
            Self(forSecureCoding: forSecureCoding, pathExtension: "json", firstCharacter: "{", decode: decodeWithJSONDecoder),
          ]
        }
      }

      return result
    }

    func encodeTestArgument(to encoder: some Encoder) throws {
      var container = encoder.unkeyedContainer()
      try container.encode(pathExtension)
      try container.encode(forSecureCoding)
      try container.encode(firstCharacter.asciiValue!)
    }

    var testDescription: String {
      "(forSecureCoding: \(forSecureCoding), extension: \(String(describingForTest: pathExtension)))"
    }
  }

  @Test("Attach Codable- and NSSecureCoding-conformant values", .serialized, arguments: CodableAttachmentArguments.all())
  func attachCodable(args: CodableAttachmentArguments) async throws {
    var name = "loremipsum"
    if let ext = args.pathExtension {
      name = "\(name).\(ext)"
    }

    func open<T>(_ attachment: borrowing Attachment<T>) throws where T: Attachable {
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { bytes in
        #expect(bytes.first == args.firstCharacter.asciiValue)
        let decodedStringValue = try args.decode(Data(bytes))
        #expect(decodedStringValue == "stringly speaking")
      }

      if let ext = args.pathExtension {
        let preferredExt = (attachment.preferredName as NSString).pathExtension
        #expect(preferredExt.caseInsensitiveCompare(ext) == .orderedSame)
      }
    }

    if args.forSecureCoding {
      let attachableValue = MySecureCodingAttachable(string: "stringly speaking")
      let attachment = Attachment(attachableValue, named: name)
      try open(attachment)
    } else {
      let attachableValue = MyCodableAttachable(string: "stringly speaking")
      let attachment = Attachment(attachableValue, named: name)
      try open(attachment)
    }
  }

  @Test("Attach NSSecureCoding-conformant value but with a JSON type")
  func attachNSSecureCodingAsJSON() async throws {
    let attachableValue = MySecureCodingAttachable(string: "stringly speaking")
    let attachment = Attachment(attachableValue, named: "loremipsum.json")
    #expect(throws: CocoaError.self) {
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { _ in }
    }
  }

  @Test("Attach NSSecureCoding-conformant value but with a nonsensical type")
  func attachNSSecureCodingAsNonsensical() async throws {
    let attachableValue = MySecureCodingAttachable(string: "stringly speaking")
    let attachment = Attachment(attachableValue, named: "loremipsum.gif")
    #expect(throws: CocoaError.self) {
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { _ in }
    }
  }

  @Test("Attach Codable-conformant value using Attachment.init(encoding:as:) and .json")
  func attachCodableWithInitEncodingAsJSON() async throws {
    let attachableValue = MyCodableAttachable(string: "stringly speaking")
    let attachment = try Attachment(encoding: attachableValue, as: .json)
    try attachment.withUnsafeBytes { bytes in
      #expect(!bytes.isEmpty)
      #expect(bytes[0] == UInt8(ascii: "{"))
    }
  }

  @Test("Attach Codable-conformant value using Attachment.init(encoding:as:) and .propertyListFormat(.xml)")
  func attachCodableWithInitEncodingAsXMLByFormat() async throws {
    let attachableValue = MyCodableAttachable(string: "stringly speaking")
    let attachment = try Attachment(encoding: attachableValue, as: .propertyListFormat(.xml))
    try attachment.withUnsafeBytes { bytes in
      #expect(!bytes.isEmpty)
      #expect(bytes[0] == UInt8(ascii: "<"))
    }
    let ext = (attachment.preferredName as NSString).pathExtension
    #expect(ext.caseInsensitiveCompare("plist") == .orderedSame)
  }

  @Test("Attach Codable-conformant value using Attachment.init(encoding:as:) and '.xml' path extension")
  func attachCodableWithInitEncodingAsXMLByPathExtension() async throws {
    let attachableValue = MyCodableAttachable(string: "stringly speaking")
    let attachment = try Attachment(encoding: attachableValue, named: "example.xml")
    try attachment.withUnsafeBytes { bytes in
      #expect(!bytes.isEmpty)
      #expect(bytes[0] == UInt8(ascii: "<"))
    }
    let ext = (attachment.preferredName as NSString).pathExtension
    #expect(ext.caseInsensitiveCompare("xml") == .orderedSame)
  }

  @Test("Attach Codable-conformant value using Attachment.init(encoding:using:) and PropertyListEncoder")
  func attachCodableWithInitEncodingUsingPropertyListEncoder() async throws {
    let attachableValue = MyCodableAttachable(string: "stringly speaking")
    let attachment = try Attachment(encoding: attachableValue, using: PropertyListEncoder())
    try attachment.withUnsafeBytes { bytes in
      #expect(!bytes.isEmpty)
      #expect(bytes[0] == UInt8(ascii: "b"))
    }
  }

  @Test("Attach Codable-conformant value using Attachment.init(encoding:using:) and JSONEncoder")
  func attachCodableWithInitEncodingUsingJSONEncoder() async throws {
    let attachableValue = MyCodableAttachable(string: "stringly speaking")
    let attachment = try Attachment(encoding: attachableValue, using: JSONEncoder())
    try attachment.withUnsafeBytes { bytes in
      #expect(!bytes.isEmpty)
      #expect(bytes[0] == UInt8(ascii: "{"))
    }
  }

#if !SWT_NO_GLOBAL_ACTORS
  @Test("Attach value with isolated Codable conformance")
  @MainActor
  func attachValueWithIsolatedCodableConformance() throws {
    let attachableValue = MyIsolatedCodable(string: "stringly speaking")
    let attachment = try Attachment(encoding: attachableValue, using: JSONEncoder())
    try attachment.withUnsafeBytes { bytes in
      #expect(!bytes.isEmpty)
      #expect(bytes[0] == UInt8(ascii: "{"))
    }
  }
#endif
#endif
#endif

#if canImport(CoreTransferable) && canImport(_Testing_CoreTransferable)
  @available(_transferableAPI, *)
  @Test("Attach Transferable-conformant value")
  func transferable() async throws {
    let value = MyTransferable()
    let attachment = try await Attachment(exporting: value, as: .plainText)
    #expect(value == attachment.attachableValue)
    try attachment.withUnsafeBytes { bytes in
      #expect(Array(bytes) == Array(MyTransferable.stringValue.utf8))
    }
  }

  @available(_transferableAPI, *)
  @Test("Attach Transferable-conformant value with a nonsensical type")
  func transferableWithNonsensicalType() async throws {
    let value = MyTransferable()
    await #expect(throws: (any Error).self) {
      _ = try await Attachment(exporting: value, as: .gif)
    }
  }

  @available(_transferableAPI, *)
  @Test("Preferred name of Transferable-conformant value")
  func transferablePreferredName() async throws {
    let value = MyTransferable()
    let attachment = try await Attachment(exporting: value)
    #expect(attachment.preferredName == "untitled.txt")
  }

  @available(_transferableAPI, *)
  @Test("Attach Transferable-conformant value with no available type")
  func transferableWithNoAvailableType() async throws {
    let value = MyBadTransferable()
    await #expect(throws: (any Error).self) {
      _ = try await Attachment(exporting: value)
    }
  }
#endif
}

extension AttachmentTests {
  @Suite("Built-in conformances")
  struct BuiltInConformances {
    var expectedValue = "abc123"

    func test(_ value: some Attachable) throws {
      let expectedCount = expectedValue.utf8.count
      #expect(value.estimatedAttachmentByteCount == expectedCount)
      let attachment = Attachment(value)
      try attachment.withUnsafeBytes { buffer in
        #expect(buffer.elementsEqual(expectedValue.utf8))
        #expect(buffer.count == expectedCount)
      }

      if #available(_spanAPI, *) {
        let span = try attachment.span
        span.withUnsafeBytes { buffer in
          #expect(buffer.elementsEqual(expectedValue.utf8))
          #expect(buffer.count == expectedCount)
        }
      }
    }

    func test(_ value: some Attachable & Sendable) throws {
      do {
        let value: some Attachable = value
        try test(value)
      }

      do {
        let attachment = Attachment(value)
        let value: some Attachable = AnyAttachable(attachment)
        try test(value)
      }

#if !SWT_NO_ABI_JSON_SCHEMA
      do {
        let attachment = Attachment(value)
        let value: some Attachable = ABI.EncodedAttachment<ABI.CurrentVersion>(encoding: attachment)
        try test(value)
      }
#endif
    }

    @Test func uint8Array() throws {
      let value: [UInt8] = Array(expectedValue.utf8)
      try test(value)
    }

    @Test func uint8ContiguousArray() throws {
      let value: ContiguousArray<UInt8> = ContiguousArray(expectedValue.utf8)
      try test(value)
    }

    @Test func uint8ArraySlice() throws {
      let value: ArraySlice<UInt8> = Array(expectedValue.utf8)[...]
      try test(value)
    }

    @Test func string() throws {
      let value = expectedValue
      try test(value)
    }

    @Test func substring() throws {
      let value: Substring = expectedValue[...]
      try test(value)
    }

#if !SWT_NO_FOUNDATION && canImport(_Testing_Foundation)
    @Test func inlineData() throws {
      let value = try #require(expectedValue.data(using: .utf8))
      try test(value)
    }

    @Test mutating func largeData() throws {
      expectedValue = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
      let value = try #require(expectedValue.data(using: .utf8))
      try test(value)
    }
#endif

    @available(_spanAPI, *)
    @Test mutating func inlineArray() throws {
      expectedValue = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
      var value = InlineArray<36, UInt8>(repeating: 0)
      try #require(expectedValue.count == value.count)
      for (i, c) in zip(value.indices, expectedValue) {
        value[i] = try #require(c.asciiValue)
      }
      expectedValue = value.span.withUnsafeBufferPointer { String(decoding: $0, as: UTF8.self) }
      try test(value)
    }
  }
}

extension AttachmentTests {
  @Suite("Image tests")
  struct ImageTests {
    enum ImageTestError: Error {
      case couldNotCreateCGContext
      case couldNotCreateCGGradient
      case couldNotCreateCGImage
    }

#if canImport(CoreGraphics) && canImport(_Testing_CoreGraphics)
    static let cgImage = Result<CGImage, any Error> {
      let size = CGSize(width: 32.0, height: 32.0)
      let rgb = CGColorSpaceCreateDeviceRGB()
      let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue
      guard let context = CGContext(
        data: nil,
        width: Int(size.width),
        height: Int(size.height),
        bitsPerComponent: 8,
        bytesPerRow: Int(size.width) * 4,
        space: rgb,
        bitmapInfo: bitmapInfo
      ) else {
        throw ImageTestError.couldNotCreateCGContext
      }
      guard let gradient = CGGradient(
        colorsSpace: rgb,
        colors: [
          CGColor(red: 1.0, green: 0.0, blue: 0.0, alpha: 1.0),
          CGColor(red: 0.0, green: 1.0, blue: 0.0, alpha: 1.0),
          CGColor(red: 0.0, green: 0.0, blue: 1.0, alpha: 1.0),
        ] as CFArray,
        locations: nil
      ) else {
        throw ImageTestError.couldNotCreateCGGradient
      }
      context.drawLinearGradient(
        gradient,
        start: .zero,
        end: CGPoint(x: size.width, y: size.height),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
      )
      guard let image = context.makeImage() else {
        throw ImageTestError.couldNotCreateCGImage
      }
      return image
    }

    @Test func attachCGImage() throws {
      let image = try Self.cgImage.get()
      let attachment = Attachment(image, named: "diamond")
      #expect(attachment.attachableValue === image)
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { buffer in
        #expect(buffer.count > 32)
      }
      Attachment.record(attachment)
    }

    @Test func attachCGImageDirectly() async throws {
      await confirmation("Attachment detected") { valueAttached in
        var configuration = Configuration()
        configuration.eventHandler = { event, _ in
          if case .valueAttached = event.kind {
            valueAttached()
          }
        }

        await Test {
          let image = try Self.cgImage.get()
          Attachment.record(image, named: "diamond.jpg")
        }.run(configuration: configuration)
      }
    }

    @Test(arguments: [Float(0.0).nextUp, 0.25, 0.5, 0.75, 1.0], [.png as UTType?, .jpeg, .gif, .image, nil])
    func attachCGImage(quality: Float, type: UTType?) throws {
      let image = try Self.cgImage.get()
      let format = type.map { AttachableImageFormat(contentType: $0, encodingQuality: quality) }
      let attachment = Attachment(image, named: "diamond", as: format)
      #expect(attachment.attachableValue === image)
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { buffer in
        #expect(buffer.count > 32)
      }
      if let ext = type?.preferredFilenameExtension {
        #expect(attachment.preferredName == ("diamond" as NSString).appendingPathExtension(ext))
      }
    }

    @Test(arguments: [AttachableImageFormat.png, .jpeg, .jpeg(withEncodingQuality: 0.5), .init(contentType: .tiff)])
    func attachCGImage(format: AttachableImageFormat) throws {
      let image = try Self.cgImage.get()
      let attachment = Attachment(image, named: "diamond", as: format)
      #expect(attachment.attachableValue === image)
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { buffer in
        #expect(buffer.count > 32)
      }
      if let ext = format.contentType.preferredFilenameExtension {
        #expect(attachment.preferredName == ("diamond" as NSString).appendingPathExtension(ext))
      }
    }

    @Test func attachCGImageWithCustomUTType() throws {
      let contentType = try #require(UTType(tag: "derived-from-jpeg", tagClass: .filenameExtension, conformingTo: .jpeg))
      let format = AttachableImageFormat(contentType: contentType)
      let image = try Self.cgImage.get()
      let attachment = Attachment(image, named: "diamond", as: format)
      #expect(attachment.attachableValue === image)
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { buffer in
        #expect(buffer.count > 32)
      }
      if let ext = format.contentType.preferredFilenameExtension {
        #expect(attachment.preferredName == ("diamond" as NSString).appendingPathExtension(ext))
      }
    }

    @Test func attachCGImageWithUnsupportedImageType() throws {
      let contentType = try #require(UTType(tag: "unsupported-image-format", tagClass: .filenameExtension, conformingTo: .image))
      let format = AttachableImageFormat(contentType: contentType)
      let image = try Self.cgImage.get()
      let attachment = Attachment(image, named: "diamond", as: format)
      #expect(attachment.attachableValue === image)
      #expect(throws: ImageAttachmentError.self) {
        try attachment.attachableValue.withUnsafeBytes(for: attachment) { _ in }
      }
    }

#if !SWT_NO_EXIT_TESTS
    @Test func cannotAttachCGImageWithNonImageType() async {
      await #expect(processExitsWith: .failure) {
        let format = AttachableImageFormat(contentType: .mp3)
        let attachment = Attachment(try Self.cgImage.get(), named: "diamond", as: format)
        try attachment.attachableValue.withUnsafeBytes(for: attachment) { _ in }
      }
    }
#endif

#if canImport(CoreImage) && canImport(_Testing_CoreImage)
    @Test func attachCIImage() throws {
      let image = CIImage(cgImage: try Self.cgImage.get())
      let attachment = Attachment(image, named: "diamond.jpg")
      #expect(attachment.attachableValue === image)
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { buffer in
        #expect(buffer.count > 32)
      }
    }
#endif

#if canImport(AppKit) && canImport(_Testing_AppKit)
    static var nsImage: NSImage {
      get throws {
        let cgImage = try cgImage.get()
        let size = CGSize(width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
        return NSImage(cgImage: cgImage, size: size)
      }
    }

    @Test func attachNSImage() throws {
      let image = try Self.nsImage
      let attachment = Attachment(image, named: "diamond.jpg")
      #expect(attachment.attachableValue.size == image.size) // NSImage makes a copy
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { buffer in
        #expect(buffer.count > 32)
      }
    }

    @Test func attachNSImageWithCustomRep() throws {
      let image = NSImage(size: NSSize(width: 32.0, height: 32.0), flipped: false) { rect in
        NSColor.red.setFill()
        rect.fill()
        return true
      }
      let attachment = Attachment(image, named: "diamond.jpg")
      #expect(attachment.attachableValue.size == image.size) // NSImage makes a copy
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { buffer in
        #expect(buffer.count > 32)
      }
    }

    @Test func attachNSImageWithSubclassedNSImage() throws {
      let image = MyImage(size: NSSize(width: 32.0, height: 32.0))
      image.addRepresentation(NSCustomImageRep(size: image.size, flipped: false) { rect in
        NSColor.green.setFill()
        rect.fill()
        return true
      })

      let attachment = Attachment(image, named: "diamond.jpg")
      #expect(attachment.attachableValue === image)
      #expect(attachment.attachableValue.size == image.size) // NSImage makes a copy
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { buffer in
        #expect(buffer.count > 32)
      }
    }

    @Test func attachNSImageWithSubclassedRep() throws {
      let image = NSImage(size: NSSize(width: 32.0, height: 32.0))
      image.addRepresentation(MyImageRep<Int>())

      let attachment = Attachment(image, named: "diamond.jpg")
      #expect(attachment.attachableValue.size == image.size) // NSImage makes a copy
      let firstRep = try #require(attachment.attachableValue.representations.first)
      #expect(!(firstRep is MyImageRep<Int>))
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { buffer in
        #expect(buffer.count > 32)
      }
    }
#endif

#if canImport(UIKit) && canImport(_Testing_UIKit)
    @Test func attachUIImage() throws {
      let image = UIImage(cgImage: try Self.cgImage.get())
      let attachment = Attachment(image, named: "diamond.jpg")
      #expect(attachment.attachableValue === image)
      try attachment.attachableValue.withUnsafeBytes(for: attachment) { buffer in
        #expect(buffer.count > 32)
      }
      Attachment.record(attachment)
    }
#endif
#endif

#if canImport(WinSDK) && canImport(_Testing_WinSDK)
    private func copyHICON() throws -> HICON {
      try #require(LoadIconA(nil, swt_IDI_SHIELD()))
    }

    @MainActor @Test func attachHICON() throws {
      let icon = try copyHICON()
      defer {
        DestroyIcon(icon)
      }

      let attachment = Attachment(icon, named: "diamond.jpeg")
      try attachment.withUnsafeBytes { buffer in
        #expect(buffer.count > 32)
      }
    }

    private func copyHBITMAP() throws -> HBITMAP {
      let (width, height) = (GetSystemMetrics(SM_CXICON), GetSystemMetrics(SM_CYICON))

      let icon = try copyHICON()
      defer {
        DestroyIcon(icon)
      }

      let screenDC = try #require(GetDC(nil))
      defer {
        ReleaseDC(nil, screenDC)
      }

      let dc = try #require(CreateCompatibleDC(nil))
      defer {
        DeleteDC(dc)
      }

      let bitmap = try #require(CreateCompatibleBitmap(screenDC, width, height))
      let oldSelectedObject = SelectObject(dc, bitmap)
      defer {
        _ = SelectObject(dc, oldSelectedObject)
      }
      DrawIcon(dc, 0, 0, icon)

      return bitmap
    }

    @MainActor @Test func attachHBITMAP() throws {
      let bitmap = try copyHBITMAP()
      defer {
        DeleteObject(bitmap)
      }

      let attachment = Attachment(bitmap, named: "diamond.png")
      try attachment.withUnsafeBytes { buffer in
        #expect(buffer.count > 32)
      }
      Attachment.record(attachment)
    }

    @MainActor @Test func attachHBITMAPAsJPEG() throws {
      let bitmap = try copyHBITMAP()
      defer {
        DeleteObject(bitmap)
      }
      let hiFi = Attachment(bitmap, named: "hifi", as: .jpeg(withEncodingQuality: 1.0))
      let loFi = Attachment(bitmap, named: "lofi", as: .jpeg(withEncodingQuality: 0.1))

      try hiFi.withUnsafeBytes { hiFi in
        try loFi.withUnsafeBytes { loFi in
          #expect(hiFi.count > loFi.count)
        }
      }
      Attachment.record(loFi)
    }

    private func copyIWICBitmap() throws -> UnsafeMutablePointer<IWICBitmap> {
      let factory = try IWICImagingFactory.create()
      defer {
        _ = factory.pointee.lpVtbl.pointee.Release(factory)
      }

      let bitmap = try copyHBITMAP()
      defer {
        DeleteObject(bitmap)
      }

      var wicBitmap: UnsafeMutablePointer<IWICBitmap>?
      let rCreate = factory.pointee.lpVtbl.pointee.CreateBitmapFromHBITMAP(factory, bitmap, nil, WICBitmapUsePremultipliedAlpha, &wicBitmap)
      guard rCreate == S_OK, let wicBitmap else {
        throw ImageAttachmentError.comObjectCreationFailed(IWICBitmap.self, rCreate)
      }
      return wicBitmap
    }

    @MainActor @Test func attachIWICBitmap() throws {
      let wicBitmap = try copyIWICBitmap()
      defer {
        _ = wicBitmap.pointee.lpVtbl.pointee.Release(wicBitmap)
      }

      let attachment = Attachment(wicBitmap, named: "diamond.png")
      try attachment.withUnsafeBytes { buffer in
        #expect(buffer.count > 32)
      }
      Attachment.record(attachment)
    }

    @MainActor @Test func attachIWICBitmapSource() throws {
      let wicBitmapSource = try copyIWICBitmap().cast(to: IWICBitmapSource.self)
      defer {
        _ = wicBitmapSource.pointee.lpVtbl.pointee.Release(wicBitmapSource)
      }

      let attachment = Attachment(wicBitmapSource, named: "diamond.png")
      try attachment.withUnsafeBytes { buffer in
        #expect(buffer.count > 32)
      }
      Attachment.record(attachment)
    }

    @MainActor @Test func pathExtensionAndCLSID() {
      let pngCLSID = AttachableImageFormat.png.encoderCLSID
      let pngFilename = AttachableImageFormat.appendPathExtension(for: pngCLSID, to: "example")
      #expect(pngFilename == "example.png")

      let jpegCLSID = AttachableImageFormat.jpeg.encoderCLSID
      let jpegFilename = AttachableImageFormat.appendPathExtension(for: jpegCLSID, to: "example")
      #expect(jpegFilename == "example.jpeg")

      let pngjpegFilename = AttachableImageFormat.appendPathExtension(for: jpegCLSID, to: "example.png")
      #expect(pngjpegFilename == "example.png.jpeg")

      let jpgjpegFilename = AttachableImageFormat.appendPathExtension(for: jpegCLSID, to: "example.jpg")
      #expect(jpgjpegFilename == "example.jpg")
    }
#endif

#if (canImport(CoreGraphics) && canImport(_Testing_CoreGraphics)) || (canImport(WinSDK) && canImport(_Testing_WinSDK))
    @Test func imageFormatFromPathExtension() {
      let format = AttachableImageFormat(pathExtension: "png")
      #expect(format != nil)
      #expect(format == .png)

      let badFormat = AttachableImageFormat(pathExtension: "no-such-image-format")
      #expect(badFormat == nil)
    }

    @Test func imageFormatEquatableConformance() {
      let format1 = AttachableImageFormat.png
      let format2 = AttachableImageFormat.jpeg
#if canImport(CoreGraphics) && canImport(_Testing_CoreGraphics)
      let format3 = AttachableImageFormat(contentType: .tiff)
#elseif canImport(WinSDK) && canImport(_Testing_WinSDK)
      let format3 = AttachableImageFormat(encoderCLSID: CLSID_WICTiffEncoder)
#endif
      #expect(format1 == format1)
      #expect(format2 == format2)
      #expect(format3 == format3)
      #expect(format1 != format2)
      #expect(format2 != format3)
      #expect(format1 != format3)

      #expect(format1.hashValue == format1.hashValue)
      #expect(format2.hashValue == format2.hashValue)
      #expect(format3.hashValue == format3.hashValue)
      #expect(format1.hashValue != format2.hashValue)
      #expect(format2.hashValue != format3.hashValue)
      #expect(format1.hashValue != format3.hashValue)
    }

    @Test func imageFormatStringification() {
      let format: AttachableImageFormat = AttachableImageFormat.png
#if canImport(CoreGraphics) && canImport(_Testing_CoreGraphics)
      #expect(String(describing: format) == UTType.png.localizedDescription!)
      #expect(String(reflecting: format) == "\(UTType.png.localizedDescription!) (\(UTType.png.identifier)) at quality 1.0")
#elseif canImport(WinSDK) && canImport(_Testing_WinSDK)
      #expect(String(describing: format) == "PNG format")
      #expect(String(reflecting: format) == "PNG format (27949969-876a-41d7-9447-568f6a35a4dc) at quality 1.0")
#endif
    }

    @Test func imageFormatStringificationWithQuality() {
      let format: AttachableImageFormat = AttachableImageFormat.jpeg(withEncodingQuality: 0.5)
#if canImport(CoreGraphics) && canImport(_Testing_CoreGraphics)
      #expect(String(describing: format) == "\(UTType.jpeg.localizedDescription!) at 50% quality")
      #expect(String(reflecting: format) == "\(UTType.jpeg.localizedDescription!) (\(UTType.jpeg.identifier)) at quality 0.5")
#elseif canImport(WinSDK) && canImport(_Testing_WinSDK)
      #expect(String(describing: format) == "JPEG format at 50% quality")
      #expect(String(reflecting: format) == "JPEG format (1a34f5c1-4a5a-46dc-b644-1f4567e7a676) at quality 0.5")
#endif
    }
#endif
  }

#if !SWT_NO_ABI_JSON_SCHEMA && !SWT_NO_CODABLE
#if !SWT_NO_FILE_IO
  @Test("Decoding an encoded attachment with path")
  func decodingAnEncodedAttachmentWithPath() throws {
    let expectedBytes = "abc123".utf8
    try withTemporaryPath { path in
      let url = URL(fileURLWithPath: path, isDirectory: false)
      try Data(expectedBytes).write(to: url)

#if os(Windows)
      let path = path.replacing(#"\"#, with: #"\\"#)
#endif
      var json = #"{"path": "\#(path)"}"#
      let eattachment = try json.withUTF8 { json in
        try JSON.decode(ABI.EncodedAttachment<ABI.v6_3>.self, from: UnsafeRawBufferPointer(json))
      }
      let attachment = Attachment(decoding: eattachment)
      #expect(attachment != nil)
      try attachment?.withUnsafeBytes { bytes in
        #expect(bytes.count == expectedBytes.count)
        #expect(bytes.elementsEqual(expectedBytes))
      }
    }
  }
#endif

  @Test("The estimated size of a byte array is accurate")
  func estimatedJSONByteCountForByteArray() {
    let context = JSON.EncodingContext()

    let byte = UInt8(100)
    #expect(byte.jsonValue(in: context).estimatedByteCount == 3)
    
    let array = [UInt8](0 ... .max)
    let jsonValue = array.jsonValue(in: context)
    #expect(jsonValue.estimatedByteCount < MemoryLayout<JSON.Number.UnsignedInteger>.stride * array.count)
  }

  @Test("Decoding an encoded attachment with bytes (experimental)")
  func decodingAnEncodedAttachmentWithBytes() throws {
    var json = #"{"_bytes": "YWJjMTIz"}"#
    let eattachment = try json.withUTF8 { json in
      try JSON.decode(ABI.EncodedAttachment<ABI.ExperimentalVersion>.self, from: UnsafeRawBufferPointer(json))
    }
    let attachment = Attachment(decoding: eattachment)
    #expect(attachment != nil)
    try attachment?.withUnsafeBytes { bytes in
      #expect(bytes.count == 6)
      #expect(bytes.elementsEqual("abc123".utf8))
    }
  }

  @Test("Decoding an encoded attachment with bytes as UInt8 array (experimental)")
  func decodingAnEncodedAttachmentWithBytesAsArray() throws {
    var json = #"{"_bytes": [1, 2, 3, 4, 5, 6]}"#
    let eattachment = try json.withUTF8 { json in
      try JSON.decode(ABI.EncodedAttachment<ABI.ExperimentalVersion>.self, from: UnsafeRawBufferPointer(json))
    }
    let attachment = Attachment(decoding: eattachment)
    #expect(attachment != nil)
    try attachment?.withUnsafeBytes { bytes in
      #expect(bytes.count == 6)
      #expect(bytes.elementsEqual([1, 2, 3, 4, 5, 6]))
    }
  }

  @Test("Decoding an encoded attachment with an error (experimental)")
  func decodingAnEncodedAttachmentWithError() throws {
    var json = #"{"_error": {"code": 123, "domain": "domain", "description": "text"}}"#
    let eattachment = try json.withUTF8 { json in
      try JSON.decode(ABI.EncodedAttachment<ABI.ExperimentalVersion>.self, from: UnsafeRawBufferPointer(json))
    }
    let attachment = Attachment(decoding: eattachment)
    #expect(attachment != nil)
    let error = #expect(throws: (any Error).self) {
      try attachment?.withUnsafeBytes { _ in }
    }
    if let error {
      #expect(error._domain == "domain")
      #expect(error._code == 123)
    }
  }

  @Test("Decoding an encoded attachment from an event")
  func decodingAnEncodedAttachmentWithEvent() throws {
    var json = #"""
      {
        "kind": "valueAttached",
        "instant": { "since1970": 0, "absolute": 0 },
        "sourceLocation": { "filePath": "/a/b/c", "line": 12345, "column": 67890 },
        "attachment": { "_bytes": "YWJjMTIz" }
      }
      """#
    let event = try json.withUTF8 { json in
      try JSON.decode(ABI.EncodedEvent<ABI.ExperimentalVersion>.self, from: UnsafeRawBufferPointer(json))
    }
    let attachment = try #require(Attachment(decoding: event))
    #expect(attachment.sourceLocation.line == 12345)
  }
#endif
}

// MARK: - Fixtures

struct MyAttachable: Attachable, ~Copyable {
  var string: String
  var errorToThrow: (any Error)?

  func withUnsafeBytes<R>(for attachment: borrowing Attachment<Self>, _ body: (UnsafeRawBufferPointer) throws -> R) throws -> R {
    if let errorToThrow {
      throw errorToThrow
    }

    var string = string
    return try string.withUTF8 { buffer in
      try body(.init(buffer))
    }
  }

  @available(_spanAPI, *)
  @_lifetime(borrow self)
  func span(for attachment: borrowing Attachment<Self>) throws(any Error) -> AttachableSpan {
    if let errorToThrow {
      throw errorToThrow
    }

    return AttachableSpan(viewing: string.utf8Span)
  }
}

@available(*, unavailable)
extension MyAttachable: Sendable {}

struct MySendableAttachable: Attachable, Sendable {
  var string: String

  func withUnsafeBytes<R>(for attachment: borrowing Attachment<Self>, _ body: (UnsafeRawBufferPointer) throws -> R) throws -> R {
    #expect(attachment.attachableValue.string == string)
    var string = string
    return try string.withUTF8 { buffer in
      try body(.init(buffer))
    }
  }

  @available(_spanAPI, *)
  @_lifetime(borrow self)
  func span(for attachment: borrowing Attachment<Self>) -> AttachableSpan {
    #expect(attachment.attachableValue.string == string)
    return AttachableSpan(viewing: string.utf8Span)
  }
}

struct MySendableAttachableWithDefaultByteCount: Attachable, Sendable {
  var string: String

  func withUnsafeBytes<R>(for attachment: borrowing Attachment<Self>, _ body: (UnsafeRawBufferPointer) throws -> R) throws -> R {
    var string = string
    return try string.withUTF8 { buffer in
      try body(.init(buffer))
    }
  }

  @available(_spanAPI, *)
  @_lifetime(borrow self)
  func span(for attachment: borrowing Attachment<Self>) -> AttachableSpan {
    return AttachableSpan(viewing: string.utf8Span)
  }
}

#if canImport(CoreTransferable) && canImport(_Testing_CoreTransferable)
struct MyTransferable: Transferable, Equatable {
  static let stringValue = "This isn't even my exported form!"

  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .plainText) { instance in
      Data(Self.stringValue.utf8)
    }
  }
}

struct MyBadTransferable: Transferable, Equatable {
  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .directory) { _ in
      throw MyError()
    }
  }
}
#endif

#if !SWT_NO_FOUNDATION && canImport(_Testing_Foundation)
#if !SWT_NO_CODABLE
struct MyCodableAttachable: Codable, Attachable, Sendable {
  var string: String
}

#if !SWT_NO_GLOBAL_ACTORS
struct MyIsolatedCodable: @MainActor Codable {
  var string: String
}
#endif
#endif

final class MySecureCodingAttachable: NSObject, NSSecureCoding, Attachable, Sendable {
  let string: String

  init(string: String) {
    self.string = string
  }

  static var supportsSecureCoding: Bool {
    true
  }

  func encode(with coder: NSCoder) {
    coder.encode(string, forKey: "string")
  }

  required init?(coder: NSCoder) {
    string = (coder.decodeObject(of: NSString.self, forKey: "string") as? String) ?? ""
  }
}

#if !SWT_NO_CODABLE
final class MyCodableAndSecureCodingAttachable: NSObject, Codable, NSSecureCoding, Attachable, Sendable {
  let string: String

  static var supportsSecureCoding: Bool {
    true
  }

  func encode(with coder: NSCoder) {
    coder.encode(string, forKey: "string")
  }

  required init?(coder: NSCoder) {
    string = (coder.decodeObject(of: NSString.self, forKey: "string") as? String) ?? ""
  }
}
#endif
#endif

#if canImport(AppKit) && canImport(_Testing_AppKit)
private final class MyImage: NSImage {
  override init(size: NSSize) {
    super.init(size: size)
  }

  required init(pasteboardPropertyList propertyList: Any, ofType type: NSPasteboard.PasteboardType) {
    fatalError("Unimplemented")
  }

  required init(coder: NSCoder) {
    fatalError("Unimplemented")
  }

  override func copy(with zone: NSZone?) -> Any {
    // Intentionally make a copy as NSImage instead of MyImage to exercise the
    // cast-failed code path in the overlay.
    NSImage()
  }
}

private final class MyImageRep<T>: NSImageRep {
  override init() {
    super.init()
    size = NSSize(width: 32.0, height: 32.0)
  }

  required init?(coder: NSCoder) {
    fatalError("Unimplemented")
  }

  override func draw() -> Bool {
    NSColor.blue.setFill()
    NSRect(origin: .zero, size: size).fill()
    return true
  }
}
#endif
