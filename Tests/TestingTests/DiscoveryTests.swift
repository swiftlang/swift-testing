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
@_spi(Experimental) @_spi(ForToolsIntegrationOnly) import _TestDiscovery

@Suite("Runtime Test Discovery Tests")
struct DiscoveryTests {
  @Test func testContentKind() {
    let kind1: TestContentKind = "abcd"
    let kind2: TestContentKind = 0x61626364
    #expect(kind1 == kind2)
    #expect(String(describing: kind1) == String(describing: kind2))
    #expect(String(describing: kind1) == "'abcd' (0x61626364)")

    let kind3: TestContentKind = 0xFF123456
    #expect(kind1 != kind3)
    #expect(kind2 != kind3)
    #expect(String(describing: kind1) != String(describing: kind3))
    #expect(String(describing: kind3).lowercased() == "0xff123456")
  }

#if !SWT_NO_CODABLE
  @Test func testContentKindCodableConformance() throws {
    let kind1: TestContentKind = "moof"
    try JSON.withEncoding(of: kind1) { data in
      let uint32 = try JSON.decode(UInt32.self, from: data)
      let kind2 = try JSON.decode(TestContentKind.self, from: data)
      #expect(uint32 == kind2.rawValue)
    }
  }
#endif

  @Test func utf8TestContentKind() {
    let kind: TestContentKind = "\u{1F3B6}"
    #expect(kind.rawValue == 0xF09F8EB6)
    #expect(String(describing: kind).uppercased() == "0XF09F8EB6")
  }

#if !SWT_NO_EXIT_TESTS
  @Test("TestContentKind rejects bad string literals")
  func badTestContentKindLiteral() async {
    await #expect(processExitsWith: .failure) {
      _ = "abc" as TestContentKind
    }
    await #expect(processExitsWith: .failure) {
      _ = "abcde" as TestContentKind
    }
  }
#endif

#if !SWT_NO_DYNAMIC_LINKING
  struct MyTestContent: DiscoverableAsTestContent {
    typealias TestContentAccessorHint = UInt32

    var value: UInt32

    static var testContentKind: TestContentKind {
      TestContentKind(rawValue: record.kind)
    }

    static var expectedHint: TestContentAccessorHint {
      0x01020304
    }

    static var expectedValue: UInt32 {
      0xCAFEF00D
    }

    static var expectedContext: UInt {
      record.context
    }

#if objectFormat(MachO)
    @section("__DATA_CONST,__swift5_tests")
#elseif objectFormat(ELF) || objectFormat(Wasm)
    @section("swift5_tests")
#elseif objectFormat(COFF)
    @section(".sw5test$B")
#else
    @__testing(warning: "Platform-specific implementation missing: test content section name unavailable")
#endif
    @used
    fileprivate static let record: __TestContentRecord = (
      0xABCD1234,
      0,
      { outValue, type, hint, _ in
        guard type.load(as: Any.Type.self) == MyTestContent.self else {
          return false
        }
        if let hint, hint.load(as: TestContentAccessorHint.self) != expectedHint {
          return false
        }
        _ = outValue.initializeMemory(as: Self.self, to: .init(value: expectedValue))
        return true
      },
      0x02040608,
      0
    )
  }

  @Test func testDiscovery() {
    // Check the type of the test record sequence (it should be lazy.)
    let allRecordsSeq = MyTestContent.allTestContentRecords()
#if SWT_FIXED_143080508
    #expect(allRecordsSeq is any LazySequenceProtocol)
    #expect(!(allRecordsSeq is [TestContentRecord<MyTestContent>]))
#endif

    // It should have exactly one matching record (because we only emitted one.)
    let allRecords = Array(allRecordsSeq)
    #expect(allRecords.count == 1)

    // Can find a single test record
    #expect(allRecords.contains { record in
      record.load()?.value == MyTestContent.expectedValue
      && record.context == MyTestContent.expectedContext
    })

    // Can find a test record with matching hint
    #expect(allRecords.contains { record in
      let hint = MyTestContent.expectedHint
      return record.load(withHint: hint)?.value == MyTestContent.expectedValue
      && record.context == MyTestContent.expectedContext
    })

    // Doesn't find a test record with a mismatched hint
    #expect(!allRecords.contains { record in
      let hint = ~MyTestContent.expectedHint
      return record.load(withHint: hint)?.value == MyTestContent.expectedValue
      && record.context == MyTestContent.expectedContext
    })
  }

  struct MyTestContentWithNonFullyInhabitedContext: DiscoverableAsTestContent {
    static var testContentKind: TestContentKind {
      0xEF012345
    }

    typealias TestContentContext = UnsafeRawPointer

#if objectFormat(MachO)
    @section("__DATA_CONST,__swift5_tests")
#elseif objectFormat(ELF) || objectFormat(Wasm)
    @section("swift5_tests")
#elseif objectFormat(COFF)
    @section(".sw5test$B")
#else
    @__testing(warning: "Platform-specific implementation missing: test content section name unavailable")
#endif
    @used
    fileprivate static let record: __TestContentRecord = (
      0xEF012345,
      0,
      { _, _, _, _ in false },
      0x12345678,
      0
    )
  }

  @Test func testDiscoveryWithNonFullyInhabitedContext() throws {
    let allRecords = MyTestContentWithNonFullyInhabitedContext.allTestContentRecords()
    let record = try #require(allRecords.first { _ in true })
    let context = unsafe unsafeBitCast(record.context, to: UnsafeRawPointer?.self)
    #expect(unsafe context == UnsafeRawPointer(bitPattern: 0x12345678))
  }
#endif
}
