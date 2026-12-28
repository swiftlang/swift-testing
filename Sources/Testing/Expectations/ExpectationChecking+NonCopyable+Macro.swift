//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

private import _TestingInternals

/// What follows are overloads of the various `__check()` functions that take
/// non-copyable, non-escapable arguments in various positions. See the original
/// declarations in `ExpectationChecking+Macro.swift` for more extensive
/// documentation.

/// Make a value representing the given non-copyable, non-escapable value
/// suitable for passing to ``Expression/capturingRuntimeValues(_:_:)``.
///
/// - Parameters:
///   - value: The value to capture.
///
/// - Returns: A copy of `value`, or some other value suitable for representing
///   it when capturing values for an expression during expectation evaluation.
///
/// If `value` actually conforms to both `Copyable` and `Escapable`, and the
/// current system supports recovering existentials from values with suppressed
/// conformances using ``makeExistential(_:)``, this function returns `value` as
/// an existential box. Otherwise, it returns a stand-in value that the testing
/// library can recognize later.
///
/// - Note: In Embedded Swift, the system never supports ``makeExistential(_:)``
///   and this function always takes its fallback path.
private func _capture<T>(_ value: borrowing T) -> Any where T: ~Copyable & ~Escapable {
#if !hasFeature(Embedded)
  if #available(_castingWithNonCopyableGenerics, *), let value = makeExistential(value) {
    return value
  }
#endif
  return UncapturableValue(value)
}

/// A type representing a value that is not capturable at runtime because it
/// is non-copyable or non-escaping.
struct UncapturableValue: Sendable, CustomTestStringConvertible {
  /// The type of the value that could not be captured.
  var typeInfo: TypeInfo

  /// Whether or not this value is a `nil` instance of an optional type (as
  /// described by ``typeInfo``.
  private var _isNil = false

  init<T>(_ value: borrowing T) where T: ~Copyable & ~Escapable {
#if !hasFeature(Embedded)
    typeInfo = TypeInfo(describing: T.self)
#else
    typeInfo = .unavailableInEmbeddedSwift
#endif
  }

  /// Construct an instance of this type specifically representing the `nil`
  /// case of a non-copyable or non-escapable optional value.
  ///
  /// - Parameters:
  ///   - optionalType: The optional type whose `nil` case is represented.
  init<T>(nilCaseOf optionalType: T?.Type) where T: ~Copyable & ~Escapable {
#if !hasFeature(Embedded)
    typeInfo = TypeInfo(describing: T?.self)
#else
    typeInfo = TypeInfo(
      fullyQualifiedNameComponents: ["Swift", "Optional<some ~Copyable & ~Escapable>"],
      unqualifiedName: "Optional<some ~Copyable & ~Escapable>"
    )
#endif
    _isNil = true
  }

  var testDescription: String {
    if _isNil {
      return _OptionalNilComparisonType.testDescription
    }
#if !hasFeature(Embedded)
    return "instance of \(typeInfo)"
#else
    return UnavailableInEmbeddedSwift.testDescription
#endif
  }
}

#if !hasFeature(Embedded)
extension UncapturableValue: CustomTestReflectable {
  var customTestMirror: Mirror {
    Mirror(self, children: [])
  }
}
#endif

// MARK: -

@_disfavoredOverload
public func __checkBinaryOperation<T, U, E>(
  _ lhs: borrowing T, _ op: (borrowing T, /* () throws(E) -> yield */ borrowing U) throws(E) -> Bool, _ rhs: /* @autoclosure () throws(E) -> yield */ borrowing U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, U: ~Copyable & ~Escapable {
  let condition = try op(lhs, rhs)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), _capture(rhs)),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

@_disfavoredOverload
public nonisolated(nonsending) func __checkBinaryOperationAsync<T, U, E>(
  _ lhs: borrowing T, _ op: nonisolated(nonsending) (borrowing T, /* nonisolated(nonsending) () async throws(E) -> yield */ borrowing U) async throws(E) -> Bool, _ rhs: /* nonisolated(nonsending) @autoclosure () async throws(E) -> yield */ borrowing U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, U: ~Copyable & ~Escapable {
  let condition = try await op(lhs, rhs)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), _capture(rhs)),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

// MARK: - Function calls

@_disfavoredOverload
public func __checkFunctionCall<T, E, each U>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, repeat each U) throws(E) -> Bool, _ arguments: repeat each U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable {
  let condition = try functionCall(lhs, repeat each arguments)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), repeat each arguments),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

@_disfavoredOverload
public nonisolated(nonsending) func __checkFunctionCallAsync<T, E, each U>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, repeat each U) async throws(E) -> Bool, _ arguments: repeat each U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable {
  let condition = try await functionCall(lhs, repeat each arguments)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), repeat each arguments),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public func __checkFunctionCall<T, E, Arg0>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, borrowing Arg0) throws(E) -> Bool, _ argument0: borrowing Arg0,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable {
  let condition = try functionCall(lhs, argument0)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), _capture(argument0)),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkFunctionCallAsync<T, E, Arg0>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, borrowing Arg0) async throws(E) -> Bool, _ argument0: borrowing Arg0,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable {
  let condition = try await functionCall(lhs, argument0)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), _capture(argument0)),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public func __checkFunctionCall<T, E, Arg0, Arg1>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, borrowing Arg0, borrowing Arg1) throws(E) -> Bool, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable {
  let condition = try functionCall(lhs, argument0, argument1)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), _capture(argument0), _capture(argument1)),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkFunctionCallAsync<T, E, Arg0, Arg1>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, borrowing Arg0, borrowing Arg1) async throws(E) -> Bool, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable {
  let condition = try await functionCall(lhs, argument0, argument1)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), _capture(argument0), _capture(argument1)),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public func __checkFunctionCall<T, E, Arg0, Arg1, Arg2>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, borrowing Arg0, borrowing Arg1, borrowing Arg2) throws(E) -> Bool, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1, _ argument2: borrowing Arg2,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable, Arg2: ~Copyable & ~Escapable {
  let condition = try functionCall(lhs, argument0, argument1, argument2)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), _capture(argument0), _capture(argument1), _capture(argument2)),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkFunctionCallAsync<T, E, Arg0, Arg1, Arg2>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, borrowing Arg0, borrowing Arg1, borrowing Arg2) async throws(E) -> Bool, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1, _ argument2: borrowing Arg2,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable, Arg2: ~Copyable & ~Escapable {
  let condition = try await functionCall(lhs, argument0, argument1, argument2)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), _capture(argument0), _capture(argument1), _capture(argument2)),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public func __checkFunctionCall<T, E, Arg0, Arg1, Arg2, Arg3>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, borrowing Arg0, borrowing Arg1, borrowing Arg2, borrowing Arg3) throws(E) -> Bool, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1, _ argument2: borrowing Arg2, _ argument3: borrowing Arg3,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable, Arg2: ~Copyable & ~Escapable {
  let condition = try functionCall(lhs, argument0, argument1, argument2, argument3)

  // A stack spill (?) in the compiler when we pass > 3 args causes a consume of
  // the latter arguments, which the compiler does not like, so we must
  // precapture any excess arguments in this case as a workaround.
  let argument3 = _capture(argument3)

  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), _capture(argument0), _capture(argument1), _capture(argument2), argument3),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkFunctionCallAsync<T, E, Arg0, Arg1, Arg2, Arg3>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, borrowing Arg0, borrowing Arg1, borrowing Arg2, borrowing Arg3) async throws(E) -> Bool, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1, _ argument2: borrowing Arg2, _ argument3: borrowing Arg3,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable, Arg2: ~Copyable & ~Escapable {
  let condition = try await functionCall(lhs, argument0, argument1, argument2, argument3)

  // A stack spill (?) in the compiler when we pass > 3 args causes a consume of
  // the latter arguments, which the compiler does not like, so we must
  // precapture any excess arguments in this case as a workaround.
  let argument3 = _capture(argument3)

  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), _capture(argument0), _capture(argument1), _capture(argument2), argument3),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public func __checkInoutFunctionCall<T, /*each*/ U, E>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, inout /*repeat each*/ U) throws(E) -> Bool, _ arguments: inout /*repeat each*/ U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, U: ~Copyable & ~Escapable {
  let condition = try functionCall(lhs, /*repeat each*/ &arguments)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), /*repeat each*/ _capture(arguments)),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkInoutFunctionCallAsync<T, /*each*/ U, E>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, inout /*repeat each*/ U) async throws(E) -> Bool, _ arguments: inout /*repeat each*/ U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable, U: ~Copyable & ~Escapable {
  let condition = try await functionCall(lhs, /*repeat each*/ &arguments)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), /*repeat each*/ _capture(arguments)),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

// MARK: - Function calls returning optionals

@_disfavoredOverload
public func __checkFunctionCall<T, each U, R, E>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, repeat each U) throws(E) -> R?, _ arguments: repeat each U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try functionCall(lhs, repeat each arguments)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), repeat each arguments)
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

@_disfavoredOverload
public nonisolated(nonsending) func __checkFunctionCallAsync<T, each U, R, E>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, repeat each U) async throws(E) -> R?, _ arguments: repeat each U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try await functionCall(lhs, repeat each arguments)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), repeat each arguments)
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

#if !SWT_FIXED_122011759
public func __checkFunctionCall<T, Arg0, R, E>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, borrowing Arg0) throws(E) -> R?, _ argument0: borrowing Arg0,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try functionCall(lhs, argument0)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), _capture(argument0))
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, R, E>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, borrowing Arg0) async throws(E) -> R?, _ argument0: borrowing Arg0,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try await functionCall(lhs, argument0)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), _capture(argument0))
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public func __checkFunctionCall<T, Arg0, Arg1, R, E>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, borrowing Arg0, borrowing Arg1) throws(E) -> R?, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try functionCall(lhs, argument0, argument1)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), _capture(argument0), _capture(argument1))
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, Arg1, R, E>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, borrowing Arg0, borrowing Arg1) async throws(E) -> R?, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try await functionCall(lhs, argument0, argument1)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), _capture(argument0), _capture(argument1))
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public func __checkFunctionCall<T, Arg0, Arg1, Arg2, R, E>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, borrowing Arg0, borrowing Arg1, borrowing Arg2) throws(E) -> R?, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1, _ argument2: borrowing Arg2,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable, Arg2: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try functionCall(lhs, argument0, argument1, argument2)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), _capture(argument0), _capture(argument1), _capture(argument2))
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, Arg1, Arg2, R, E>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, borrowing Arg0, borrowing Arg1, borrowing Arg2) async throws(E) -> R?, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1, _ argument2: borrowing Arg2,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable, Arg2: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try await functionCall(lhs, argument0, argument1, argument2)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), _capture(argument0), _capture(argument1), _capture(argument2))
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public func __checkFunctionCall<T, Arg0, Arg1, Arg2, Arg3, R, E>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, borrowing Arg0, borrowing Arg1, borrowing Arg2, borrowing Arg3) throws(E) -> R?, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1, _ argument2: borrowing Arg2, _ argument3: borrowing Arg3,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable, Arg2: ~Copyable & ~Escapable, Arg3: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try functionCall(lhs, argument0, argument1, argument2, argument3)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), _capture(argument0), _capture(argument1), _capture(argument2), _capture(argument3))
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, Arg1, Arg2, Arg3, R, E>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, borrowing Arg0, borrowing Arg1, borrowing Arg2, borrowing Arg3) async throws(E) -> R?, _ argument0: borrowing Arg0, _ argument1: borrowing Arg1, _ argument2: borrowing Arg2, _ argument3: borrowing Arg3,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, Arg0: ~Copyable & ~Escapable, Arg1: ~Copyable & ~Escapable, Arg2: ~Copyable & ~Escapable, Arg3: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try await functionCall(lhs, argument0, argument1, argument2, argument3)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), _capture(argument0), _capture(argument1), _capture(argument2), _capture(argument3))
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}
#endif

public func __checkInoutFunctionCall<T, /*each*/ U, R, E>(
  _ lhs: borrowing T, calling functionCall: (borrowing T, inout /*repeat each*/ U) throws(E) -> R?, _ arguments: inout /*repeat each*/ U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, U: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try functionCall(lhs, /*repeat each*/ &arguments)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), /*repeat each*/ _capture(arguments))
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkInoutFunctionCallAsync<T, /*each*/ U, R, E>(
  _ lhs: borrowing T, calling functionCall: nonisolated(nonsending) (borrowing T, inout /*repeat each*/ U) async throws(E) -> R?, _ arguments: inout /*repeat each*/ U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> where T: ~Copyable & ~Escapable, U: ~Copyable & ~Escapable, R: ~Copyable {
  let optionalValue = try await functionCall(lhs, /*repeat each*/ &arguments)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), /*repeat each*/ _capture(arguments))
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

// MARK: - Property access

public func __checkPropertyAccess<T, E>(
  _ lhs: borrowing T, getting memberAccess: (borrowing T) throws(E) -> Bool,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable {
  let condition = try memberAccess(lhs)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), condition),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkPropertyAccessAsync<T, E>(
  _ lhs: borrowing T, getting memberAccess: nonisolated(nonsending) (borrowing T) async throws(E) -> Bool,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> where T: ~Copyable & ~Escapable {
  let condition = try await memberAccess(lhs)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(lhs), condition),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public func __checkPropertyAccess<T, U, E>(
  _ lhs: borrowing T, getting memberAccess: (borrowing T) throws(E) -> /* yield */ U?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<U, any Error> where T: ~Copyable & ~Escapable, U: ~Copyable {
  let optionalValue = try memberAccess(lhs)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), optionalValue as Any??)
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkPropertyAccessAsync<T, U, E>(
  _ lhs: borrowing T, getting memberAccess: nonisolated(nonsending) (borrowing T) async throws(E) -> /* yield */ U?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<U, any Error> where T: ~Copyable & ~Escapable, U: ~Copyable {
  let optionalValue = try await memberAccess(lhs)
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, _capture(lhs), optionalValue as Any??)
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

// MARK: - Casting

#if !hasFeature(Embedded)
#if !hasFeature(NoncopyableCasting)
@available(*, unavailable, message: "Conditional casting of non-copyable and non-escapable values requires a newer compiler.")
#endif
@_lifetime(copy value)
public func __checkCast<V, T>(
  _ value: consuming V,
  as _: T.Type,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<T, any Error> where V: ~Copyable & ~Escapable, T: ~Copyable & ~Escapable {
  let originalValue = _capture(value)
#if hasFeature(NoncopyableCasting)
  let optionalValue = value as? T
#else
  let optionalValue: T? = nil
  _ = consume value
#endif
  return _checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??, originalValue, V.self)
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

#if !hasFeature(NoncopyableCasting)
@available(*, unavailable, message: "Conditional casting of non-copyable and non-escapable values requires a newer compiler.")
#endif
@_lifetime(copy value)
public func __checkCastAsync<V, T>(
  _ value: consuming V,
  as type: T.Type,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<T, any Error> where V: ~Copyable & ~Escapable, T: ~Copyable & ~Escapable {
#if hasFeature(NoncopyableCasting)
  __checkCast(
    value,
    as: type,
    expression: expression(),
    negationCount: negationCount,
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
#else
  swt_unreachable()
#endif
}

#if hasFeature(NoncopyableCasting)
public func __checkCast<V, T>(
  _ value: borrowing V,
  is _: T.Type,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<Void, any Error> where V: ~Copyable & ~Escapable, T: ~Copyable & ~Escapable {
  let condition = value is T
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, _capture(value), V.self),
    difference: nil,
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

public nonisolated(nonsending) func __checkCastAsync<V, T>(
  _ value: borrowing V,
  is type: T.Type,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async -> Result<Void, any Error> where V: ~Copyable & ~Escapable, T: ~Copyable & ~Escapable {
  __checkCast(
    value,
    is: type,
    expression: expression(),
    negationCount: negationCount,
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}
#endif
#endif

// MARK: - Optional unwrapping

/// The common implementation of `__check()` functions that produce optional
/// values from non-copyable or non-escapable values.
///
/// For more information, see the implementation of `__checkValue()` for
/// copyable/escapable types in `ExpectationChecking+Macro.swift`.
private func _checkValue<T>(
  _ optionalValue: consuming T?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  expressionWithCapturedRuntimeValues: (inout __Expression, Any) -> Void,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<T, any Error> where T: ~Copyable & ~Escapable {
  let result = __checkValue(
    optionalValue != nil,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: {
      var expression = expression()
      switch optionalValue {
      case let .some(optionalValue):
        expressionWithCapturedRuntimeValues(&expression, _capture(optionalValue))
      case nil:
        expressionWithCapturedRuntimeValues(&expression, UncapturableValue(nilCaseOf: T?.self))
      }
      return expression
    }(),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
  switch result {
  case .success:
    return .success(optionalValue!)
  case let .failure(error):
    return .failure(error)
  }
}

@_lifetime(copy optionalValue)
public func __checkValue<T>(
  _ optionalValue: consuming T?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  expressionWithCapturedRuntimeValues: @autoclosure () -> __Expression? = nil,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<T, any Error> where T: ~Copyable & ~Escapable {
  _checkValue(
    optionalValue,
    expression: expression(),
    expressionWithCapturedRuntimeValues: { expression, optionalValue in
      expression = expression.capturingRuntimeValues(optionalValue as Any??)
    },
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

@_lifetime(copy optionalValue)
public nonisolated(nonsending) func __checkValueAsync<T>(
  _ optionalValue: consuming T?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  expressionWithCapturedRuntimeValues: @autoclosure () -> __Expression? = nil,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async -> Result<T, any Error> where T: ~Copyable & ~Escapable {
  __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expressionWithCapturedRuntimeValues(),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}
