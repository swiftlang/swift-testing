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

extension Test.Case.Argument {
  /// A type representing an argument's value.
  struct Value: Sendable {
    /// An enumeration representing the different kinds of argument value.
    private enum _Kind: Sendable {
      /// The value is copyable.
      ///
      /// - Parameters:
      ///   - wrappedValue: The represented value.
      case copyable(_ wrappedValue: any Sendable)

      /// The value is non-copyable.
      ///
      /// - Parameters:
      ///   - getAllocatedValue: A function that returns an instance of
      ///   	`Allocated` that owns the non-copyable wrapped value.
      ///   - typeInfo: The type of the wrapped value.
      indirect case nonCopyable(_ getAllocatedValue: @Sendable () -> any AnyObject & Sendable /* Allocated<T?> */, typeInfo: TypeInfo)
    }

    /// The kind of value represented by this instance.
    private let _kind: _Kind

    /// Storage for ``testDescription``.
    let _testDescription: String?

    init<T>(_ wrappedValue: T, testDescription: String? = nil) where T: Sendable & Copyable {
      _kind = .copyable(wrappedValue)
      self._testDescription = testDescription
    }

    init<T>(_ wrappedValue: T, testDescription: String? = nil) where T: Sendable & Copyable & CustomTestStringConvertible {
      _kind = .copyable(wrappedValue)
      _testDescription = testDescription ?? String(describingForTest: wrappedValue)
    }

    @available(_castingWithNonCopyableGenerics, *)
    init<T>(gettingValueWith getAllocatedValue: @escaping @Sendable () -> Allocated<T?>, testDescription: String? = nil) where T: Sendable & ~Copyable {
#if !hasFeature(Embedded)
      _kind = .nonCopyable(getAllocatedValue, typeInfo: TypeInfo(describing: T.self))
#else
      _kind = .nonCopyable(getAllocatedValue, typeInfo: .unavailableInEmbeddedSwift)
#endif
      self._testDescription = testDescription
    }

    /// Construct an instance of this type representing a tuple of two other
    /// other instances.
    ///
    /// - Parameters:
    ///   - value1: The instance representing the first element of the tuple.
    ///   - value2: The instance representing the second element of the tuple.
    ///
    /// - Precondition: The values represented by `value1` and `value2` both
    ///   conform to `Copyable`.
    init(tupleOf value1: Value, _ value2: Value) {
      guard let wrappedValue1 = value1.wrappedValue(as: (any Sendable).self),
            let wrappedValue2 = value2.wrappedValue(as: (any Sendable).self) else {
        preconditionFailure("Attempted to create a tuple containing a non-copyable element. \(fileABugMessage)")
      }
#if !hasFeature(Embedded)
      func open<W1, W2>(_ wrappedValue1: W1, _ wrappedValue2: W2) -> (W1, W2) where W1: Sendable, W2: Sendable {
        (wrappedValue1, wrappedValue2)
      }
      let wrappedValue = open(wrappedValue1, wrappedValue2)
#else
      let wrappedValue = (wrappedValue1, wrappedValue2)
#endif
      let testDescription = "(\(value1.testDescription), \(value2.testDescription))"
      self.init(wrappedValue, testDescription: testDescription)
    }
  }
}

// MARK: -

#if !hasFeature(Embedded)
extension Test.Case.Argument.Value {
  /// The type of this instance's wrapped value.
  ///
  /// This property is necessary to support move-only values as their types are
  /// obscured behind `Allocated` and are difficult to recover directly.
  var typeInfo: TypeInfo {
    switch _kind {
    case let .copyable(value):
      TypeInfo(describingTypeOf: value)
    case let .nonCopyable(_, typeInfo):
      typeInfo
    }
  }
}
#endif

// MARK: -

extension Test.Case.Argument.Value {
  /// Get the underlying argument value as an instance of the given type.
  ///
  /// - Parameters:
  ///   - type: The expected type of the value.
  ///
  /// - Returns: The underlying argument value, cast to `type`, or `nil` if it
  ///   was not an instance of (nor could otherwise be cast to) `type`.
  func wrappedValue<T>(as type: T.Type) -> /* yield */ T? where T: Copyable {
    switch _kind {
    case let .copyable(wrappedValue):
      return wrappedValue as? T
    case .nonCopyable:
      // If the underlying value is non-copyable, it cannot be an instance of a
      // copyable type.
      return nil
    }
  }

  /// Get the underlying argument value as an instance of the given type.
  ///
  /// - Parameters:
  ///   - type: The expected type of the value.
  ///
  /// - Returns: The underlying argument value, cast to `type`, or `nil` if it
  ///   was not an instance of (nor could otherwise be cast to) `type`.
  @available(_castingWithNonCopyableGenerics, *)
  subscript<T>(wrappedValueAs type: T.Type) -> T? where T: ~Copyable {
    _read {
      switch _kind {
      case .copyable:
#if !hasFeature(Embedded)
        // If the value and expected type are both copyable, try to pass the
        // value through the runtime's full conditional casting logic.
        if let type = makeExistential(type) {
          // We know that `type` conforms to `Sendable` due to the generic
          // constraints on this function.
          yield reinterpretCast(wrappedValue(as: type), to: T.self)
          return
        }
#else
        // Conditional casting from `T: ~Copyable` to `T: Copyable` is not
        // available in Embedded Swift.
        break
#endif
      case let .nonCopyable(getAllocatedValue, _):
        // If a type is non-copyable, it must match exactly or we cannot perform
        // the cast.
        if let allocatedValue = getAllocatedValue() as? Allocated<T?> {
          yield allocatedValue.value
          return
        }
      }

      yield nil
    }
  }
}

// MARK: - CustomTestStringConvertible

extension Test.Case.Argument.Value: CustomTestStringConvertible {
  var testDescription: String {
    if let _testDescription {
      return _testDescription
    }
#if !hasFeature(Embedded)
    switch _kind {
    case let .copyable(wrappedValue):
      return String(describingForTest: wrappedValue)
    case .nonCopyable:
      // TODO: extend CustomTestStringConvertible to ~Copyable
      return "(instance of \(typeInfo))"
    }
#else
    return UnavailableInEmbeddedSwift.testDescription
#endif
  }
}
