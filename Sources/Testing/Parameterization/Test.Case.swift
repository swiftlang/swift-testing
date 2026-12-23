//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023–2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

extension Test {
  /// A single test case from a parameterized ``Test``.
  ///
  /// A test case represents a test run with a particular combination of inputs.
  /// Tests that are _not_ parameterized map to a single instance of
  /// ``Test/Case``.
  public struct Case: Sendable {
    /// An enumeration describing the various kinds of test cases.
    private enum _Kind: Sendable {
      /// A test case associated with a non-parameterized test function.
      ///
      /// There is only one test case with this kind associated with each
      /// non-parameterized test function.
      case nonParameterized

      /// A test case associated with a parameterized test function.
      ///
      /// - Parameters:
      ///   - arguments: The arguments passed to the parameterized test function
      ///     this test case is associated with.
      ///   - discriminator: A number used to distinguish this test case from
      ///     others associated with the same parameterized test function whose
      ///     arguments have the same ID.
      ///   - isStable: Whether or not this test case is considered stable
      ///     across successive runs.
      case parameterized(arguments: [Argument], discriminator: Int, isStable: Bool)
    }

    /// The kind of this test case.
    private var _kind: _Kind

    /// The arguments passed to this test case, if any.
    ///
    /// The value of this property is a collection of ``Argument`` instances
    /// that represent each argument passed to the test function. To get the
    /// value of an argument as a particular Swift type, call its
    /// ``Test/Case/Argument/value(as:)-1agmn`` function.
    ///
    /// If you pass a collection of tuples as an argument list to the test
    /// function's ``Test(_:_:arguments:)-(_,_,C)`` attribute, and the test
    /// function takes multiple arguments (that is, the test function
    /// _destructures_ those tuples), then the value of this property represents
    /// the elements of the tuple as discrete elements:
    ///
    /// ```swift
    /// @Test(arguments: [(1, "Hot Dog"), (2, "Falafel"), /* ... */])
    /// func `Meal combos`(comboNumber: Int, protein: String) {
    ///   #expect(Test.Case.current?.arguments.count == 2)
    /// }
    /// ```
    ///
    /// If this test case represents the single test case of a non-parameterized
    /// test, the value of this property is an empty collection.
    @_spi(Experimental)
    public var arguments: [Argument] {
      borrowing get {
        switch _kind {
        case .nonParameterized:
          return []
        case let .parameterized(arguments, _, _):
          return arguments
        }
      }
    }

    /// A number used to distinguish this test case from others associated with
    /// the same parameterized test function whose arguments have the same ID.
    ///
    /// As an example, imagine the same argument is passed more than once to a
    /// parameterized test:
    ///
    /// ```swift
    /// @Test(arguments: [1, 1])
    /// func example(x: Int) { ... }
    /// ```
    ///
    /// There will be two ``Test/Case`` instances associated with this test
    /// function. Each will represent one instance of the repeated argument `1`,
    /// and each will have a different value for this property.
    ///
    /// The value of this property for successive runs of the same test are not
    /// guaranteed to be the same. The value of this property may be equal for
    /// two test cases associated with the same test if the IDs of their
    /// arguments are different. The value of this property is `nil` for the
    /// single test case associated with a non-parameterized test function.
    @_spi(Experimental) @_spi(ForToolsIntegrationOnly)
    public internal(set) var discriminator: Int? {
      get {
        switch _kind {
        case .nonParameterized:
          nil
        case let .parameterized(_, discriminator, _):
          discriminator
        }
      }
      set {
        switch _kind {
        case .nonParameterized:
          precondition(newValue == nil, "A non-nil discriminator may only be set for a test case which is parameterized.")
        case let .parameterized(arguments, _, isStable):
          guard let newValue else {
            preconditionFailure("A nil discriminator may only be set for a test case which is not parameterized.")
          }
          _kind = .parameterized(arguments: arguments, discriminator: newValue, isStable: isStable)
        }
      }
    }

    /// Whether or not this test case is considered stable across successive
    /// runs.
    @_spi(Experimental) @_spi(ForToolsIntegrationOnly)
    public var isStable: Bool {
      switch _kind {
      case .nonParameterized:
        true
      case let .parameterized(_, _, isStable):
        isStable
      }
    }

    private init(kind: _Kind, body: nonisolated(nonsending) @escaping @Sendable () async throws -> Void) {
      _kind = kind
      _body = body
    }

    /// Initialize a test case by pairing values with their corresponding
    /// parameters to form the ``arguments`` array.
    ///
    /// - Parameters:
    ///   - values: The values passed to the parameters for this test case.
    ///   - parameters: The parameters of the test function for this test case.
    ///   - body: The body closure of this test case.
    ///
    /// If `values` and `parameters` are both empty arrays, the test function
    /// `body` is non-parameterized.
    init(
      values: [Argument.Value],
      parameters: [Parameter],
      body: nonisolated(nonsending) @escaping @Sendable () async throws -> Void
    ) {
      if values.isEmpty && parameters.isEmpty {
        self.init(kind: .nonParameterized, body: body)
      } else {
        let (arguments, isStable) = Argument.makeArguments(withValues: values, for: parameters)
        self.init(kind: .parameterized(arguments: arguments, discriminator: 0, isStable: isStable), body: body)
      }
    }

    /// Whether or not this test case is from a parameterized test.
    public var isParameterized: Bool {
      switch _kind {
      case .nonParameterized:
        false
      case .parameterized:
        true
      }
    }

    /// The body closure of this test case.
    private var _body: nonisolated(nonsending) @Sendable () async throws -> Void

    /// Invoke the body closure of this test case.
    ///
    /// - Parameters:
    ///   - configuration: The configuration to use for running.
    ///
    /// Do not call this function directly. Always use a ``Runner`` to invoke a
    /// test or test case.
    nonisolated(nonsending) func run(configuration: borrowing Configuration) async throws {
#if !hasFeature(Embedded)
      if let actor = configuration.defaultSynchronousIsolationContext {
        func runIsolated(to actor: isolated some Actor) async throws {
          try await _body()
        }
        return try await runIsolated(to: actor)
      }
#endif
      try await _body()
    }
  }

  /// A type representing a single parameter to a parameterized test function.
  ///
  /// This represents the parameter itself, and does not contain a specific
  /// value that might be passed via this parameter to a test function. To
  /// obtain the arguments of a particular ``Test/Case`` paired with their
  /// corresponding parameters, use ``Test/Case/arguments``.
  @_spi(Experimental) @_spi(ForToolsIntegrationOnly)
  public struct Parameter: Sendable {
    /// The zero-based index of this parameter within its associated test's
    /// parameter list.
    public var index: Int

    /// The first name of this parameter.
    public var firstName: String

    /// The second name of this parameter, if specified.
    public var secondName: String?

    /// Information about the type of this parameter.
    ///
    /// The value of this property represents the type of the parameter, but
    /// arguments passed to this parameter may be of different types. For
    /// example, an argument may be a subclass or conforming type of the
    /// declared parameter type.
    ///
    /// For information about runtime type of an argument to a parameterized
    /// test, use ``TypeInfo/init(describingTypeOf:)``, passing the argument
    /// value obtained by calling ``Test/Case/Argument/value``.
    @_spi(ForToolsIntegrationOnly)
    public var typeInfo: TypeInfo

    init(index: Int, firstName: String, secondName: String? = nil, typeInfo: TypeInfo) {
      self.index = index
      self.firstName = firstName
      self.secondName = secondName
      self.typeInfo = typeInfo
    }

#if !hasFeature(Embedded)
    init(index: Int, firstName: String, secondName: String? = nil, type: any ~Copyable.Type) {
      self.init(index: index, firstName: firstName, secondName: secondName, typeInfo: TypeInfo(describing: type))
    }
#endif
  }
}

#if !SWT_NO_CODABLE
// MARK: - Codable

extension Test.Parameter: Codable {}
#endif

// MARK: - Equatable, Hashable

extension Test.Parameter: Equatable, Hashable {}

#if !SWT_NO_SNAPSHOT_TYPES
// MARK: - Snapshotting

extension Test.Case {
  /// A serializable snapshot of a ``Test/Case`` instance.
  @_spi(ForToolsIntegrationOnly)
  public struct Snapshot: Sendable, Codable {
    /// The ID of this test case.
    public var id: ID

    /// The arguments passed to this test case.
    public var arguments: [Argument.Snapshot]

    /// Whether or not this test case is from a parameterized test.
    public var isParameterized: Bool {
      !arguments.isEmpty
    }

    /// Initialize an instance of this type by snapshotting the specified test
    /// case.
    ///
    /// - Parameters:
    ///   - testCase: The original test case to snapshot.
    public init(snapshotting testCase: borrowing Test.Case) {
      self.id = testCase.id
      switch testCase._kind {
      case .nonParameterized:
        self.arguments = []
      case let .parameterized(arguments, _, _):
        self.arguments = arguments.map(Test.Case.Argument.Snapshot.init)
      }
    }
  }
}

extension Test.Case.Argument {
  /// A serializable snapshot of a ``Test/Case/Argument`` instance.
  @_spi(ForToolsIntegrationOnly)
  public struct Snapshot: Sendable, Codable {
    /// The ID of this parameterized test argument, if any.
    public var id: Test.Case.Argument.ID?

    /// A representation of this parameterized test argument's
    /// ``Test/Case/Argument/value`` property.
    public var value: Expression.Value

    /// The parameter of the test function to which this argument was passed.
    public var parameter: Test.Parameter

    /// Initialize an instance of this type by snapshotting the specified test
    /// case argument.
    ///
    /// - Parameters:
    ///   - argument: The original test case argument to snapshot.
    public init(snapshotting argument: Test.Case.Argument) {
      id = argument.id
      let argumentValue = argument.value(as: Any.self) ?? ()
      value = Expression.Value(reflecting: argumentValue) ?? .init(describing: argumentValue)
      parameter = argument.parameter
    }
  }
}
#endif
