//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

@_spi(Experimental) @_spi(ForToolsIntegrationOnly) @testable import Testing

struct MoveOnlyArgumentValue: Sendable, ~Copyable {
  var x: Int
}

struct `InlineArray Argument Tests` {
  @available(_inlineArrayAPI, *)
  @Test(arguments: [1, 2, 3] as InlineArray)
  func `Copyable argument value`(_ value: Int) {
    #expect(value > 0)
    #expect(value <= 3)
  }

  @available(_inlineArrayAPI, *)
  @Test(arguments: [(1, 0xA), (2, 0xB), (3, 0xC)] as InlineArray)
  func `Copyable argument value as 2-tuple`(xy: (Int, Int8)) {
    #expect(xy.0 == Int(xy.1 - 0xA + 1))
  }

  @available(_inlineArrayAPI, *)
  @Test(arguments: [(1, 0xA), (2, 0xB), (3, 0xC)] as InlineArray)
  func `Copyable argument value as desugared 2-tuple`(x: Int, y: Int8) {
    #expect(x == Int(y - 0xA + 1))
  }

  @available(_inlineArrayAPI, *)
  @Test(arguments: [MoveOnlyArgumentValue(x: 123)] as InlineArray)
  func `Move-only argument value`(_ value: borrowing MoveOnlyArgumentValue) throws {
    #expect(value.x == 123)

    let arguments = try #require(Test.Case.current?.arguments)
    try #require(arguments.count == 1)
    for argument in arguments {
#if !hasFeature(Embedded)
      #expect(argument.typeInfo == TypeInfo(describing: MoveOnlyArgumentValue.self))
#endif
      #expect((argument.type == MoveOnlyArgumentValue.self) as Bool)
      switch argument[valueAs: MoveOnlyArgumentValue.self] {
      case let .some(argumentValue):
        #expect((argumentValue.x == 123) as Bool)
      case nil:
        Issue.record("Could not get value of argument \(argument)")
      }
    }
  }
}
