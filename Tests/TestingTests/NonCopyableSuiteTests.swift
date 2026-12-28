//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

@testable @_spi(ForToolsIntegrationOnly) import Testing

@Suite("Non-Copyable/Non-Escapable Tests")
struct NonCopyableTests: ~Copyable & ~Escapable {
  @Test static func staticMe() {}
  @Test borrowing func borrowMe() {}
  @Test consuming func consumeMe() {}
  @Test mutating func mutateMe() {}

  @Test borrowing func typeComparison() {
    let lhs = TypeInfo(describing: Self.self)
    let rhs = TypeInfo(describing: Self.self)

    #expect(lhs == rhs)
    #expect(lhs.hashValue == rhs.hashValue)
  }

  @Test borrowing func mangledTypeName() {
    #expect(TypeInfo(describing: Self.self).mangledName != nil)
  }

  borrowing func borrowMeAndReturnTrue() -> Bool { true }

  @Test func functionCalling() {
    #expect(self.borrowMeAndReturnTrue())
  }

  struct NonCopyableResultValue: ~Copyable {}
  borrowing func borrowMeAndReturnOptionalNonCopyableValue() -> NonCopyableResultValue? { NonCopyableResultValue() }

  @Test func functionCallingReturningOptionalNonCopyableValue() throws {
    let _ = try #require(self.borrowMeAndReturnOptionalNonCopyableValue())
  }

  var isCorrect: Bool { true }

  @Test func propertyReading() {
    #expect(self.isCorrect)
  }

#if hasFeature(NoncopyableCasting)
  @Test func casting() {
    let value = NonCopyableResultValue() as any ~Copyable
    #expect(value is NonCopyableResultValue)
  }
#endif
}

extension NonCopyableTests {
  @Test borrowing func testNotAnXCTestCaseMethod() {}
}
