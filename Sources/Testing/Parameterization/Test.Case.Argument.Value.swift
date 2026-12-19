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
    /// The type of any wrapped value.
    typealias WrappedType = any (Sendable & ~Copyable).Type

    /// An enumeration representing the different kinds of argument value.
    private enum _Kind: Sendable {
      /// The value is copyable.
      ///
      /// - Parameters:
      ///   - wrappedValue: The represented value.
      case copyable(_ wrappedValue: any Sendable)

      /// The value is a 2-tuple of copyable values.
      ///
      /// - Parameters:
      ///   - wrappedValue1: The first element of the tuple.
      ///   - wrappedValue2: The second element of the tuple.
      indirect case tuple(_ wrappedValue1: any Sendable, _ wrappedValue2: any Sendable)

#if !hasFeature(Embedded)
      /// The value is non-copyable.
      ///
      /// - Parameters:
      ///   - allocatedValue: An instance of `Allocated` that owns the
      ///     non-copyable wrapped value.
      ///   - typeInfo: The type of the wrapped value.
      indirect case nonCopyable(_ allocatedValue: any AnyObject & Sendable /* Allocated<T?> */, typeInfo: TypeInfo)
#else
      /// The value is non-copyable.
      ///
      /// - Parameters:
      ///   - allocatedValue: An instance of `Allocated` that owns the
      ///     non-copyable wrapped value.
      ///   - typeInfo: Unused.
      indirect case nonCopyable(_ allocatedValue: any AnyObject & Sendable /* Allocated<T?> */, typeInfo: Void = ())
#endif
    }

    /// The kind of value represented by this instance.
    private var _kind: _Kind

#if hasFeature(Embedded)
    /// The type of the wrapped value.
    private var _type: WrappedType
#endif

    /// Storage for ``testDescription``.
    private var _testDescription: String?

    init<T>(_ wrappedValue: T, testDescription: String? = nil) where T: Sendable & Copyable {
      _kind = .copyable(wrappedValue)
#if hasFeature(Embedded)
      _type = T.self
#endif
      _testDescription = testDescription
    }

    init<T>(_ wrappedValue: T, testDescription: String? = nil) where T: Sendable & Copyable & CustomTestStringConvertible {
      _kind = .copyable(wrappedValue)
#if hasFeature(Embedded)
      _type = T.self
#endif
      _testDescription = testDescription ?? String(describingForTest: wrappedValue)
    }

    @available(_castingWithNonCopyableGenerics, *)
    init<T>(_ allocatedValue: Allocated<T?>, testDescription: String? = nil) where T: Sendable & ~Copyable {
#if !hasFeature(Embedded)
      _kind = .nonCopyable(allocatedValue, typeInfo: TypeInfo(describing: T.self))
#else
      _kind = .nonCopyable(allocatedValue)
      _type = T.self
#endif
      _testDescription = testDescription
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
    init<T, U>(tupleOf value1: Value, _ value2: Value, type: (T, U).Type) where T: Sendable & Copyable, U: Sendable & Copyable {
      guard let wrappedValue1 = value1.wrappedValue(as: T.self),
            let wrappedValue2 = value2.wrappedValue(as: U.self) else {
#if !hasFeature(Embedded)
        preconditionFailure("Attempted to create a tuple containing an element of an unexpected type (expected '(\(T.self), \(U.self)', got '(\(value1.type), \(value2.type))'). \(fileABugMessage)")
#else
        preconditionFailure("Attempted to create a tuple containing an element of an unexpected type. \(fileABugMessage)")
#endif
      }
      _kind = .tuple(wrappedValue1, wrappedValue2)
#if hasFeature(Embedded)
      _type = (T, U).self
#endif
      _testDescription = "(\(value1.testDescription), \(value2.testDescription))"
    }
  }
}

// MARK: -

extension Test.Case.Argument.Value {
#if !hasFeature(Embedded)
  /// The type of this instance's wrapped value.
  var typeInfo: TypeInfo {
    switch _kind {
    case let .copyable(wrappedValue):
      return TypeInfo(describingTypeOf: wrappedValue)
    case let .tuple(wrappedValue1, wrappedValue2):
      func open<T, U>(_ wrappedValue1: T, _ wrappedValue2: U) -> TypeInfo where T: Sendable, U: Sendable {
        TypeInfo(describing: (T, U).self)
      }
      return open(wrappedValue1, wrappedValue2)
    case let .nonCopyable(_, typeInfo):
      return typeInfo
    }
  }
#endif

  /// The type of this instance's wrapped value.
  var type: WrappedType {
#if !hasFeature(Embedded)
    if let type = typeInfo.type {
      // We know this type conforms to Sendable, so perform a bit cast to
      // satisfy the compiler.
      return unsafeBitCast(type, to: WrappedType.self)
    }
    return WrappedType.self
#else
    return _type
#endif
  }
}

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
    case let .tuple(wrappedValue1, wrappedValue2):
#if !hasFeature(Embedded)
      return (wrappedValue1, wrappedValue2) as? T
#else
      return reinterpretCast((wrappedValue1, wrappedValue2), to: T.self)
#endif
    case let .nonCopyable(allocatedValue, _):
      // If a value is stored as non-copyable, it must match exactly or we
      // cannot perform the cast.
      if let allocatedValue = allocatedValue as? Allocated<T?> {
        return allocatedValue.value
      }
      return nil
    }
  }

#if hasFeature(Embedded)
  func wrappedValue<T, U>(as type: (T, U).Type) -> /* yield */ (T, U)? where T: Copyable, U: Copyable {
    switch _kind {
    case let .copyable(wrappedValue):
      return wrappedValue as? (T, U)
    case let .tuple(wrappedValue1, wrappedValue2):
      guard let wrappedValue1 = wrappedValue1 as? T, let wrappedValue2 = wrappedValue2 as? U else {
        return nil
      }
      return (wrappedValue1, wrappedValue2)
    case .nonCopyable:
      // If a value is stored as non-copyable, it must match exactly or we
      // cannot perform the cast.
      if let allocatedValue = allocatedValue as? Allocated<(T, U)?> {
        return allocatedValue.value
      }
      return nil
    }
  }
#endif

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
      case .copyable, .tuple:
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
      case let .nonCopyable(allocatedValue, _):
        // If a type is non-copyable, it must match exactly or we cannot perform
        // the cast.
        if let allocatedValue = allocatedValue as? Allocated<T?> {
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
    case .tuple, .nonCopyable:
      // TODO: extend CustomTestStringConvertible to ~Copyable
      return "(instance of \(typeInfo))"
    }
#else
    return UnavailableInEmbeddedSwift.testDescription
#endif
  }
}
