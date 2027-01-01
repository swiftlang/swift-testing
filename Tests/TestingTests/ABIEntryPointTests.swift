//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if !SWT_NO_ABI_ENTRY_POINT && !SWT_NO_CODABLE
@testable @_spi(Experimental) @_spi(ForToolsIntegrationOnly) import Testing
private import _TestingInternals

#if !os(anyAppleOS) && canImport(Synchronization)
import Synchronization
#endif

@Suite("ABI entry point tests")
struct ABIEntryPointTests {
  @Test func v0() async throws {
    var arguments = __CommandLineArguments_v0()
    arguments.filter = ["NonExistentTestThatMatchesNothingHopefully"]
    arguments.eventStreamSchemaVersion = "0"
    arguments.verbosity = .min

    let result = try await _invokeEntryPointV0(passing: arguments) { recordJSON in
      let record = try! JSON.decode(ABI.Record<ABI.v0>.self, from: recordJSON)
      _ = record.kind
    }

    #expect(result)
  }

  @Test("v0 entry point with a large number of filter arguments")
  func v0_manyFilters() async throws {
    var arguments = __CommandLineArguments_v0()
    arguments.filter = (1...100).map { "NonExistentTestThatMatchesNothingHopefully_\($0)" }
    arguments.eventStreamSchemaVersion = "0"
    arguments.verbosity = .min

    let result = try await _invokeEntryPointV0(passing: arguments)

    #expect(result)
  }

  @Test("v0 entry point listing tests only")
  func v0_listingTestsOnly() async throws {
    var arguments = __CommandLineArguments_v0()
    arguments.listTests = true
    arguments.eventStreamSchemaVersion = "0"
    arguments.verbosity = .min

    try await confirmation("Test matched", expectedCount: 1...) { testMatched in
      _ = try await _invokeEntryPointV0(passing: arguments) { recordJSON in
        let record = try! JSON.decode(ABI.Record<ABI.v0>.self, from: recordJSON)
        if case .test = record.kind {
          testMatched()
        } else {
          Issue.record("Unexpected record \(record)")
        }
      }
    }
  }

  @Test("v0 entry point listing and decoding test records")
  func v0_listingAndDecodingTests() async throws {
    var arguments = __CommandLineArguments_v0()
    arguments.listTests = true
    arguments.eventStreamSchemaVersion = "0"
    arguments.verbosity = .min
    arguments.filter = ["ABIEntryPointTests"]

    let testIDs = Mutex<[Test.ID]>()

    _ = try await _invokeEntryPointV0(passing: arguments) { recordJSON in
      #expect(throws: Never.self) {
        let record = try JSON.decode(ABI.Record<ABI.v0>.self, from: recordJSON)
        guard case let .test(encodedTest) = record.kind else {
          Issue.record("Unexpected record \(record)")
          return
        }
        let test = try #require(Test(decoding: encodedTest))
        testIDs.withLock { $0.append(test.id) }
        #expect(test.id.moduleName.hasSuffix("Tests"))
        #expect(!test.id.nameComponents.isEmpty)
        if !test.isSuite {
          let functionName = try #require(test.id.nameComponents.last)
          #expect(functionName == test.name)
          #expect(test.id.sourceLocation != nil)
          if test.isParameterized {
            let parameters = try #require(test.parameters)
            #expect(parameters.count > 0)
          }
        }
      }
    }

    // The set of tests reported by `swift test list` will include some of our
    // fixture suites that are intentionally not annotated `@Suite(.hidden)`, so
    // we can't just compare the two sets of IDs for equality. This doesn't
    // affect external test targets that can't use `.hidden` anyway.
    let idsFromEntryPoint = Set(testIDs.rawValue)
    let idsFromAll = await Test.all.filter { !$0.isHidden }.map(\.id)
    for id in idsFromAll {
      #expect(idsFromEntryPoint.contains(id))
    }
  }

  private func _invokeEntryPointV0(
    passing arguments: __CommandLineArguments_v0,
    recordHandler: @escaping @Sendable (_ recordJSON: borrowing Span<UInt8>) -> Void = { _ in }
  ) async throws -> Bool {
#if !(os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android)) && !SWT_NO_DYNAMIC_LINKING
    // Get the ABI entry point by dynamically looking it up at runtime.
    //
    // NOTE: The standard linkers on these platforms do not export symbols from
    // executables, so dlsym() does not let us find this function on these
    // platforms when built as an executable rather than a dynamic library.
    let abiv0_getEntryPoint = unsafe try withTestingLibraryImageAddress { testingLibrary in
      unsafe try #require(
        symbol(in: testingLibrary, named: "swt_abiv0_getEntryPoint").map {
          unsafe castCFunction(at: $0, to: (@convention(c) () -> UnsafeRawPointer).self)
        }
      )
    }
#endif
    let abiEntryPoint = unsafe unsafeBitCast(abiv0_getEntryPoint(), to: ABI.v0.EntryPoint.self)

    let argumentsJSON = unsafe try JSON.withEncoding(of: arguments) { argumentsJSON in
      let result = UnsafeMutableRawBufferPointer.allocate(byteCount: argumentsJSON.count, alignment: 1)
      argumentsJSON.withUnsafeBytes { unsafe result.copyMemory(from: $0) }
      return unsafe result
    }
    defer {
      unsafe argumentsJSON.deallocate()
    }

    // Call the entry point function.
    return unsafe try await abiEntryPoint(.init(argumentsJSON)) { recordJSON in
      unsafe recordHandler(Span(viewing: recordJSON.bytes))
    }
  }

  @Test func decodeEmptyConfiguration() throws {
    #expect(throws: DecodingError.self) {
      _ = try JSON.decode(__CommandLineArguments_v0.self, from: Span())
    }
  }

  @Test func decodeWrongRecordVersion() throws {
    let record = ABI.Record<ABI.v6_3>(encoding: Test {})
    let error = try JSON.withEncoding(of: record) { recordJSON in
      try #require(throws: DecodingError.self) {
        _ = try JSON.decode(ABI.Record<ABI.v0>.self, from: recordJSON)
      }
    }
    guard case let .dataCorrupted(context) = error else {
      throw error
    }
    #expect(context.debugDescription == "Unexpected record version 6.3 (expected 0).")
  }

  @Test func decodeVersionNumber() throws {
    let version0 = try JSON.withEncoding(of: 0) { versionJSON in
      try JSON.decode(VersionNumber.self, from: versionJSON)
    }
    #expect(version0 == VersionNumber(0, 0))

    let version1_2_3 = try JSON.withEncoding(of: "1.2.3") { versionJSON in
      try JSON.decode(VersionNumber.self, from: versionJSON)
    }
    #expect(version1_2_3.majorComponent == 1)
    #expect(version1_2_3.minorComponent == 2)
    #expect(version1_2_3.patchComponent == 3)

    #expect(throws: DecodingError.self) {
      _ = try JSON.withEncoding(of: "not.valid") { versionJSON in
        try JSON.decode(VersionNumber.self, from: versionJSON)
      }
    }
  }

  @Test(arguments: [
    (VersionNumber(-1, 0), "-1"),
    (VersionNumber(0, 0), "0"),
    (VersionNumber(1, 0), "1.0"),
    (VersionNumber(2, 0), "2.0"),
    (VersionNumber("0.0.1"), "0.0.1"),
    (VersionNumber("0.1.0"), "0.1"),
  ]) func abiVersionStringConversion(version: VersionNumber?, expectedString: String) throws {
    let version = try #require(version)
    #expect(String(describing: version) == expectedString)
  }

  @Test func badABIVersionString() {
    let version = VersionNumber("not.valid")
    #expect(version == nil)
  }

  @Test func overflowingABIVersionString() {
    let version = VersionNumber("\(CUnsignedLongLong.max).\(CUnsignedLongLong.max)")
    #expect(version == nil)
  }

  @Test func abiVersionStringWithInvalidCharacters() {
    let version = VersionNumber("123qqq.0")
    #expect(version == nil)
  }

  @Test func abiVersionComparisons() throws {
    var versions = [VersionNumber]()
    for major in 0 ..< 10 {
      let version = try #require(VersionNumber("\(major)"))
      versions.append(version)
      for minor in 0 ..< 10 {
        let version = try #require(VersionNumber("\(major).\(minor)"))
        versions.append(version)
        for patch in 0 ..< 10 {
          let version = try #require(VersionNumber("\(major).\(minor).\(patch)"))
          versions.append(version)
        }
      }
    }
    #expect(versions == versions.shuffled().sorted())
  }

#if !SWT_NO_FILE_IO
  @Test func experimentalVersionIsAccepted() {
    #expect(throws: Never.self) {
      try withTemporaryPath { path in
        var args = __CommandLineArguments_v0()
        args.eventStreamVersionNumber = ABI.ExperimentalVersion.versionNumber
        args.eventStreamOutputPath = path
        _ = try configurationForEntryPoint(from: args)
      }
    }
  }
#endif

  func decodeMetadataValue<T>(forKey key: String, ofType type: T.Type) throws -> T where T: Decodable {
    let cString = unsafe try #require(_swift_testing_copyMetadataValue(key, 0))
    defer {
#if !hasFeature(Embedded)
      unsafe free(cString)
#else
      unsafe cString.deallocate()
#endif
    }
#if !hasFeature(Embedded)
    let byteCount = unsafe strlen(cString)
#else
    let byteCount = (0...).first { unsafe cString[$0] == 0 }!
#endif
    let buffer = unsafe UnsafeRawBufferPointer(start: cString, count: byteCount)
    return try JSON.decode(type, from: Span(viewing: unsafe buffer.bytes))
  }

  @Test func copyMetadataValue() throws {
    let lowerBound = try decodeMetadataValue(forKey: "_minimumSupportedABIVersion", ofType: ABI.VersionNumber.self)
    #expect(lowerBound == ABI.v0.versionNumber)
    let upperBound = try decodeMetadataValue(forKey: "_maximumSupportedABIVersion", ofType: ABI.VersionNumber.self)
    #expect(upperBound == ABI.CurrentVersion.versionNumber)
  }
}

#if !SWT_NO_DYNAMIC_LINKING
private func withTestingLibraryImageAddress<R>(_ body: (ImageAddress?) throws -> R) throws -> R {
  let addressInTestingLibrary = unsafe unsafeBitCast(ABI.v0.entryPoint, to: UnsafeRawPointer.self)

  var testingLibraryAddress: ImageAddress?
#if os(anyAppleOS)
  var info = unsafe Dl_info()
  try #require(unsafe 0 != dladdr(addressInTestingLibrary, &info))

  unsafe testingLibraryAddress = dlopen(info.dli_fname, RTLD_NOLOAD)
  try #require(unsafe testingLibraryAddress != nil)
  defer {
    unsafe dlclose(testingLibraryAddress)
  }
#elseif os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android)
  // We can't dynamically look up a function linked into the test executable on
  // ELF-based platforms.
#elseif os(Windows)
  let flags = DWORD(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS)
  unsafe try addressInTestingLibrary.withMemoryRebound(to: CWideChar.self, capacity: MemoryLayout<UnsafeRawPointer>.stride / MemoryLayout<CWideChar>.stride) { addressInTestingLibrary in
    try #require(unsafe GetModuleHandleExW(flags, addressInTestingLibrary, &testingLibraryAddress))
  }
  defer {
    unsafe FreeLibrary(testingLibraryAddress)
  }
#else
#warning("Platform-specific implementation missing: cannot find the testing library image the test suite is linked against")
#endif

  return unsafe try body(testingLibraryAddress)
}
#endif
#endif
