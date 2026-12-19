//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023–2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

private import _TestingInternals

extension Test.Case {
  /// A type representing an argument passed to a parameter of a parameterized
  /// test function.
  @_spi(Experimental)
  public struct Argument: Sendable {
    /// A type representing the stable, unique identifier of a parameterized
    /// test argument.
    @_spi(ForToolsIntegrationOnly)
    public struct ID: Sendable {
      /// The raw bytes of this instance's identifier.
      public var bytes: [UInt8]

      init(bytes: some Sequence<UInt8>) {
        self.bytes = Array(bytes)
      }
    }

    /// This parameterized test argument's value.
    var value: Value

    /// Get the value of this argument as an instance of the given type.
    ///
    /// - Parameters:
    ///   - type: The expected type of this argument.
    ///
    /// - Returns: The value of this argument, cast to `type`, or `nil` if it
    ///   was not an instance of (nor could otherwise be cast to) `type`.
    public func value<T>(as type: T.Type) -> /* yield */ T? where T: Copyable {
      value.wrappedValue(as: type)
    }

#if hasFeature(Embedded)
    public func value<T, U>(as type: (T, U).Type) -> /* yield */ (T, U)? where T: Copyable, U: Copyable {
      value.wrappedValue(as: type)
    }
#endif

    /// Get the value of this argument as an instance of the given type.
    ///
    /// - Parameters:
    ///   - type: The expected type of this argument.
    ///
    /// - Returns: The value of this argument, cast to `type`, or `nil` if it
    ///   was not an instance of (nor could otherwise be cast to) `type`.
    @available(_castingWithNonCopyableGenerics, *)
    @available(*, unavailable, message: "Support for yield-once functions has not been implemented in the compiler yet.")
    public func value<T>(as type: T.Type) -> /* yield */ T? where T: ~Copyable {
      swt_unreachable()
    }

    /// Get the value of this argument as an instance of the given type.
    ///
    /// - Parameters:
    ///   - type: The expected type of this argument.
    ///
    /// - Returns: The value of this argument, cast to `type`, or `nil` if it
    ///   was not an instance of (nor could otherwise be cast to) `type`.
    ///
    /// - Bug: This subscript should be a member function, ``value(as:)-19fhf``,
    ///   but support for yield-once functions has not been implemented in the
    ///   compiler yet.
    @_spi(Experimental) // separate from Test.Case.Argument!
    @available(_castingWithNonCopyableGenerics, *)
    public subscript<T>(valueAs type: T.Type) -> T? where T: ~Copyable {
      _read {
        yield value[wrappedValueAs: type]
      }
    }

    /// The type of this parameterized test argument's value.
    var typeInfo: TypeInfo {
#if !hasFeature(Embedded)
      value.typeInfo
#else
      parameter.typeInfo
#endif
    }

    /// The type of this parameterized test argument's value.
    public var type: any (Sendable & ~Copyable).Type {
      value.typeOfWrappedValue
    }

    /// The ID of this parameterized test argument.
    ///
    /// The uniqueness of this value is narrow: it is considered unique only
    /// within the scope of the parameter of the test function this argument
    /// was passed to.
    ///
    /// ## See Also
    ///
    /// - ``CustomTestArgumentEncodable``
    @_spi(ForToolsIntegrationOnly)
    public var id: ID

    /// The parameter of the test function to which this argument was passed.
    @_spi(ForToolsIntegrationOnly)
    public var parameter: Test.Parameter

    init(id: ID, value: Value, parameter: Test.Parameter) {
      self.id = id
      self.value = value
      self.parameter = parameter
    }
  }
}

// MARK: - Making arguments from parameters

extension Test.Case.Argument {
  /// Make a sequence of instances of this type corresponding to the given test
  /// function parameters.
  ///
  /// - Parameters:
  ///   - values: The values passed as arguments to some test case.
  ///   - parameters: The parameters of the test function for some test case.
  ///
  /// - Returns: A tuple containing a sequence of instances of `Argument`
  ///   corresponding to the inputs as well as a flag indicating if the
  ///   arguments' IDs are stable over time.
  static func makeArguments(
    withValues values: some Sequence<Value>,
    for parameters: some Sequence<Test.Parameter>
  ) -> ([Self], isStable: Bool) {
    var isStable = true

    let arguments = zip(values, parameters).map { value, parameter in
      var stableArgumentID: ID?

      // Attempt to get a stable, encoded representation of this value if no
      // such attempts for previous values have failed.
      if isStable {
        do {
          let wrappedValue = value.wrappedValue(as: (any Sendable).self) ?? ()
          stableArgumentID = try .init(identifying: wrappedValue, parameter: parameter)
        } catch {
          // FIXME: Capture the error and propagate to the user, not as a test
          // failure but as an advisory warning. A missing stable argument ID
          // will prevent re-running the test case, but isn't a blocking issue.
        }
      }

      let argumentID: ID
      if let stableArgumentID {
        argumentID = stableArgumentID
      } else {
        // If we couldn't get a stable representation of at least one value,
        // give up and consider the overall test case non-stable. This allows
        // skipping unnecessary work later: if any individual argument doesn't
        // have a stable ID, there's no point encoding the values which _are_
        // encodable.
        isStable = false
        argumentID = .init(bytes: String(describingForTest: value).utf8)
      }

      return Self(id: argumentID, value: value, parameter: parameter)
    }

    return (arguments, isStable)
  }
}

#if !SWT_NO_CODABLE
// MARK: - Codable

extension Test.Case.Argument.ID: Codable {}
#endif

// MARK: - Equatable, Hashable

extension Test.Case.Argument.ID: Equatable, Hashable {}

// MARK: - CustomStringConvertible, CustomTestStringConvertible

extension Test.Case.Argument: CustomStringConvertible, CustomTestStringConvertible {
  public var description: String {
    String(describingForTest: value)
  }

  public var testDescription: String {
    String(describingForTest: value)
  }
}

extension Test.Case.Argument.ID: CustomTestStringConvertible {
  public var testDescription: String {
    String(describingForTest: bytes)
  }
}
