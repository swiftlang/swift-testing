//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

@_spi(Experimental) import Testing

struct EvenNumberTrait: TestTrait, TestScoping {
  func provideScope(for test: Test, testCase: Test.Case?, performing function: () async throws -> Void) async throws {
    guard let testCase else {
      return try await function()
    }
    if let argumentValue = testCase.arguments.first?.value(as: Int.self) {
      guard argumentValue.isMultiple(of: 2) else {
        try Test.cancel("Even numbers not allowed!")
      }
    }
    try await function()
  }
}

extension Trait where Self == EvenNumberTrait {
  static var evenNumbersOnly: Self {
    Self()
  }
}

@Suite struct `Embedded Swift Testing Showcase (Experimental Edition)!` {
  @available(_inlineArrayAPI, *)
  @Test(.evenNumbersOnly, arguments: 1 ..< 10)
  func `Test.Case.Argument filtering`(i: Int) {
    #expect(i.isMultiple(of: 2))
  }

  @available(_inlineArrayAPI, *)
  @Test(arguments: 1 ... 5, "abcdef")
  func `2-tuple arguments`(i: (Int, Character)) throws {
    let argument = try #require(Test.Case.current?.arguments.first)
    let value = try #require(argument.value(as: (Int, Character).self))
    #expect(value.0 < 6)
    #expect(value.1.isLowercase)

    let untypedValue = argument.value(as: (any Sendable, any Sendable).self)
    #expect((untypedValue != nil) as Bool)
  }
}
