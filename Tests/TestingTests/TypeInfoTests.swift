//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

@testable @_spi(ForToolsIntegrationOnly) import Testing
private import _TestingInternals

extension TypeInfo {
  func withStringsOnly() -> Self {
    Self(fullyQualifiedNameComponents: fullyQualifiedNameComponents, unqualifiedName: unqualifiedName, mangledName: mangledName)
  }
}

@Suite("TypeInfo Tests")
struct TypeInfoTests {
  @Test(arguments: [
    (
      String.self,
      TypeInfo(fullyQualifiedName: "Swift.String", unqualifiedName: "String", mangledName: "")
    ),
    (
      [String].self,
      TypeInfo(fullyQualifiedName: "Swift.Array<Swift.String>", unqualifiedName: "Array<String>", mangledName: "")
    ),
    (
      [Test].self,
      TypeInfo(fullyQualifiedName: "Swift.Array<\(testingModuleABIName).Test>", unqualifiedName: "Array<Test>", mangledName: "")
    ),
    (
      (key: String, value: Int).self,
      TypeInfo(fullyQualifiedNameComponents: ["(key: Swift.String, value: Swift.Int)"], unqualifiedName: "(key: String, value: Int)", mangledName: "")
    ),
    (
      (() -> String).self,
      TypeInfo(fullyQualifiedNameComponents: ["() -> Swift.String"], unqualifiedName: "() -> String", mangledName: "")
    ),
  ] as [(Any.Type, TypeInfo)])
  func initWithType(type: Any.Type, expectedTypeInfo: TypeInfo) {
    let typeInfo = TypeInfo(describing: type)
    #expect(typeInfo == expectedTypeInfo)
  }

  @Test func typeNameInExtensionIsMungedCorrectly() {
    #expect(String(reflecting: String.NestedType.self) == "(extension in TestingTests):Swift.String.NestedType")
    #expect(TypeInfo(describing: String.NestedType.self).fullyQualifiedName == "Swift.String.NestedType")
  }

  @Test func typeNameOfFunctionIsMungedCorrectly() {
    typealias T = (Int, String) -> Bool
    #expect(TypeInfo(describing: T.self).fullyQualifiedName == "(Swift.Int, Swift.String) -> Swift.Bool")
  }

  @Test("Splitting raw identifiers",
        arguments: [
          ("Foo.Bar", ["Foo", "Bar"]),
          ("`Foo`.Bar", ["`Foo`", "Bar"]),
          ("`Foo`.`Bar`", ["`Foo`", "`Bar`"]),
          ("Foo.`Bar`", ["Foo", "`Bar`"]),
          ("Foo.`Bar`.Quux", ["Foo", "`Bar`", "Quux"]),
          ("Foo.`B.ar`.Quux", ["Foo", "`B.ar`", "Quux"]),

          // These have substrings we intentionally strip out.
          ("Foo.`B.ar`.(unknown context at $0).Quux", ["Foo", "`B.ar`", "Quux"]),
          ("(extension in Module):Foo.`B.ar`.(unknown context at $0).Quux", ["Foo", "`B.ar`", "Quux"]),
          ("(extension in `Module`):Foo.`B.ar`.(unknown context at $0).Quux", ["Foo", "`B.ar`", "Quux"]),
          ("(extension in `Module`):`Foo`.`B.ar`.(unknown context at $0).Quux", ["`Foo`", "`B.ar`", "Quux"]),
          ("(extension in `Mo:dule`):`Foo`.`B.ar`.(unknown context at $0).Quux", ["`Foo`", "`B.ar`", "Quux"]),
          ("(extension in `Module`):`F:oo`.`B.ar`.(unknown context at $0).Quux", ["`F:oo`", "`B.ar`", "Quux"]),
          ("`(extension in Foo):Bar`.Baz", ["`(extension in Foo):Bar`", "Baz"]),
          ("(extension in `(extension in Foo2):Bar2`):`(extension in Foo):Bar`.Baz", ["`(extension in Foo):Bar`", "Baz"]),

          // These aren't syntactically valid, but we should at least not crash.
          ("Foo.`B.ar`.Quux.`Alpha`..Beta", ["Foo", "`B.ar`", "Quux", "`Alpha`", "", "Beta"]),
          ("Foo.`B.ar`.Quux.`Alpha", ["Foo", "`B.ar`", "Quux", "`Alpha"]),
          ("Foo.`B.ar`.Quux.`Alpha``", ["Foo", "`B.ar`", "Quux", "`Alpha``"]),
          ("Foo.`B.ar`.Quux.`Alpha...", ["Foo", "`B.ar`", "Quux", "`Alpha..."]),
        ]
  )
  func rawIdentifiers(fqn: String, expectedComponents: [String]) throws {
    let actualComponents = TypeInfo.fullyQualifiedNameComponents(ofTypeWithName: fqn)
    #expect(expectedComponents == actualComponents)
  }

  // As above, but round-tripping through .fullyQualifiedName.
  @Test("Round-tripping raw identifiers",
        arguments: [
          ("Foo.Bar", ["Foo", "Bar"]),
          ("`Foo`.Bar", ["`Foo`", "Bar"]),
          ("`Foo`.`Bar`", ["`Foo`", "`Bar`"]),
          ("Foo.`Bar`", ["Foo", "`Bar`"]),
          ("Foo.`Bar`.Quux", ["Foo", "`Bar`", "Quux"]),
          ("Foo.`B.ar`.Quux", ["Foo", "`B.ar`", "Quux"]),

          // These aren't syntactically valid, but we should at least not crash.
          ("Foo.`B.ar`.Quux.`Alpha`..Beta", ["Foo", "`B.ar`", "Quux", "`Alpha`", "", "Beta"]),
          ("Foo.`B.ar`.Quux.`Alpha", ["Foo", "`B.ar`", "Quux", "`Alpha"]),
          ("Foo.`B.ar`.Quux.`Alpha``", ["Foo", "`B.ar`", "Quux", "`Alpha``"]),
          ("Foo.`B.ar`.Quux.`Alpha...", ["Foo", "`B.ar`", "Quux", "`Alpha..."]),
        ]
  )
  func roundTrippedRawIdentifiers(fqn: String, expectedComponents: [String]) throws {
    let typeInfo = TypeInfo(fullyQualifiedName: fqn, unqualifiedName: "", mangledName: "")
    #expect(typeInfo.fullyQualifiedName == fqn)
    #expect(typeInfo.fullyQualifiedNameComponents == expectedComponents)
  }

  @Test("Raw identifier with a combining character on its backtick")
  func rawIdentifierWithCombiningCharacter() {
    let fullyQualifiedName = "`\u{301}foo\u{301}`\u{301}.bar"
    let typeInfo = TypeInfo(fullyQualifiedName: fullyQualifiedName, mangledName: nil)
    #expect(typeInfo.fullyQualifiedNameComponents == ["`\u{0301}foo\u{301}`\u{301}", "bar"])
  }

  @Test(
    arguments: [
      String.self,
      String.NestedType.self,
      SomeEnum.self,
    ] as [Any.Type]
  ) func mangledTypeName(type: Any.Type) throws {
    let mangledNameFromRuntime = try #require(_mangledTypeName(type))
    let mangledNameFromRuntimeWithPrefix = "$s\(mangledNameFromRuntime)"
    #expect(mangledNameFromRuntimeWithPrefix == TypeInfo(describing: type).mangledName)
  }

  @Test func isImportedFromC() {
    #expect(!TypeInfo(describing: String.self).isImportedFromC)
    #expect(TypeInfo(describing: SWTTestEnumeration.self).isImportedFromC)
  }

  @Test func isSwiftEnumeration() {
    let typeInfo = TypeInfo(describing: SomeEnum.self)
    #expect(typeInfo.isSwiftEnumeration)
    #expect(!typeInfo.withStringsOnly().isSwiftEnumeration) // doesn't work with mangled names
  }

  @Test(
    arguments: [
      String.self,
      ObjectIdentifier.self,
    ] as [Any.Type]
  ) func isNotSwiftEnumeration(type: Any.Type) {
    let typeInfo = TypeInfo(describing: type)
    #expect(!typeInfo.isSwiftEnumeration)
    #expect(!typeInfo.withStringsOnly().isSwiftEnumeration) // doesn't work with mangled names
  }

  @Test(
    arguments: [
      Void.self,
      (Int, String).self,
      (x: Int, y: String).self,
    ] as [Any.Type]
  ) func isSwiftTuple(type: Any.Type) {
    let typeInfo = TypeInfo(describing: type)
    #expect(typeInfo.isSwiftTuple)
    #expect(!typeInfo.withStringsOnly().isSwiftTuple) // doesn't work with mangled names
  }

  @Test(
    arguments: [
      SomeEnum.self,
      unsafe __requiringUnsafe(UnsafeCurrentTask.self), // different compiler versions consider this safe/unsafe
      (@convention(thin) () -> ()).self,
    ] as [Any.Type]
  ) func isNotSwiftTuple(type: Any.Type) {
    let typeInfo = TypeInfo(describing: type)
    #expect(!typeInfo.isSwiftTuple)
    #expect(!typeInfo.withStringsOnly().isSwiftTuple) // doesn't work with mangled names
  }

  @Test(
    arguments: [
      (() -> ()).self,
      (@Sendable () -> ()).self,
      (@convention(c) () -> ()).self,
      (@Sendable () async throws -> ()).self,
    ] as [Any.Type]
  ) func isFunction(type: Any.Type) {
    let typeInfo = TypeInfo(describing: type)
    #expect(typeInfo.isFunction)
    #expect(!typeInfo.withStringsOnly().isFunction) // doesn't work with mangled names
  }

  @Test(
    arguments: [
      String.self,
      SomeEnum.self,
      unsafe __requiringUnsafe(UnsafeCurrentTask.self), // different compiler versions consider this safe/unsafe
    ] as [Any.Type]
  ) func isNotFunction(type: Any.Type) {
    let typeInfo = TypeInfo(describing: type)
    #expect(!typeInfo.isFunction)
    #expect(!typeInfo.withStringsOnly().isSwiftTuple) // doesn't work with mangled names
  }

  @Test func typeOfMoveOnlyValueIsInferred() {
    let value = MoveOnlyType()
    #expect(TypeInfo(describingTypeOf: value).unqualifiedName == "MoveOnlyType")
  }

  @Test func typeNameWithGenericClause() {
    let type = Array<Int>.self
    let nameComponents = TypeInfo(describing: type).fullyQualifiedNameComponents
    #expect(nameComponents == ["Swift", "Array<Swift.Int>"])
  }

  @Test func typeNameWithNestedGenericClauses() {
    let type = Array<Array<Int>>.self
    let nameComponents = TypeInfo(describing: type).fullyQualifiedNameComponents
    #expect(nameComponents == ["Swift", "Array<Swift.Array<Swift.Int>>"])
  }

  @Test func typeNameWithGenericClausesAndBackTicks() {
    let nameComponents = TypeInfo(fullyQualifiedName: "A.`B<C>`<D`>`>.E<`F`.G>", mangledName: nil).fullyQualifiedNameComponents
    #expect(nameComponents == ["A", "`B<C>`<D`>`>", "E<`F`.G>"])
  }

  @Test func typeNameWithTuple() {
    let type = (Int, Double).self
    let nameComponents = TypeInfo(describing: type).fullyQualifiedNameComponents
    #expect(nameComponents == ["(Swift.Int, Swift.Double)"])
  }

  @Test func typeNameWithTupleInGenericClause() {
    let type = Array<(Int, Double)>.self
    let nameComponents = TypeInfo(describing: type).fullyQualifiedNameComponents
    #expect(nameComponents == ["Swift", "Array<(Swift.Int, Swift.Double)>"])
  }

  @Test func typeNameWithFunction() {
    let type = (@Sendable (Int) -> String).self
    let nameComponents = TypeInfo(describing: type).fullyQualifiedNameComponents
    #expect(nameComponents == ["@Sendable (Swift.Int) -> Swift.String"])
  }

  @Test func typeNameWithTupleAndFunction() {
    let type = (lhs: @Sendable (Int) -> String, rhs: (Int, Double)).self
    let nameComponents = TypeInfo(describing: type).fullyQualifiedNameComponents
    #expect(nameComponents == ["(lhs: @Sendable (Swift.Int) -> Swift.String, rhs: (Swift.Int, Swift.Double))"])
  }

  @Test func typeNameWithTupleAndFunctionAndSomeGenericsForGoodMeasure() {
    let type = (lhs: @Sendable (Array<Int>) -> String, rhs: (Int, Set<Double>)).self
    let nameComponents = TypeInfo(describing: type).fullyQualifiedNameComponents
    #expect(nameComponents == ["(lhs: @Sendable (Swift.Array<Swift.Int>) -> Swift.String, rhs: (Swift.Int, Swift.Set<Swift.Double>))"])
  }
}

// MARK: - Fixtures

extension String {
  enum NestedType {}
}

private enum SomeEnum {}

private struct MoveOnlyType: ~Copyable {}
