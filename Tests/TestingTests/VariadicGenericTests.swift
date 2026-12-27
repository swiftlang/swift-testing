//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

import Testing
private import _TestingInternals

@Test func variadicCStringArguments() async throws {
  #expect(unsafe swt_pointersNotEqual2("abc", "123"))
  #expect(unsafe swt_pointersNotEqual3("abc", "123", "def"))
  unsafe #expect(swt_pointersNotEqual4("abc", "123", "def", "456"))
}
