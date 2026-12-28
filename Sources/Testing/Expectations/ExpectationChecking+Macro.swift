//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// - Parameters:
///   - condition: The condition to be evaluated.
///   - expression: The expression, corresponding to `condition`, that is being
///     evaluated (if available at compile time.)
///   - expressionWithCapturedRuntimeValues: The expression, corresponding to
///     `condition` and with runtime values captured, that is being evaluated
///     (if available at compile time.)
///   - difference: The difference between the operands in `condition`, if
///     available. Most callers should pass `nil`.
///   - comments: An array of comments describing the expectation. This array
///     may be empty.
///   - isRequired: Whether or not the expectation is required. The value of
///     this argument does not affect whether or not an error is thrown on
///     failure.
///   - sourceLocation: The source location of the expectation.
///
/// - Returns: A `Result<Void, any Error>`. If `condition` is `true`, the result
///   is `.success`. If `condition` is `false`, the result is an instance of
///   ``ExpectationFailedError`` describing the failure.
///
/// If the condition evaluates to `false`, an ``Issue`` is recorded for the test
/// that is running in the current task.
///
/// The odd error-handling convention in this function is necessary so that we
/// don't accidentally suppress errors thrown from subexpressions inside the
/// condition. For example, assuming there is a function
/// `func f() throws -> Bool`, the following calls should _not_ throw an
/// instance of ``ExpectationFailedError``, but should also not prevent an error
/// from being thrown by `f()`:
///
/// ```swift
/// try #expect(f))
/// #expect(try f())
/// ```
///
/// And the following call should generate a compile-time error:
///
/// ```swift
/// #expect(f()) // ERROR: Call can throw but is not marked with 'try'
/// ```
///
/// By _returning_ the error this function "throws", we can customize whether or
/// not we throw that error during macro resolution without affecting any errors
/// thrown by the condition expression passed to it.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkValue(
  _ condition: Bool,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  expressionWithCapturedRuntimeValues: @autoclosure () -> __Expression? = nil,
  mismatchedErrorDescription: @autoclosure () -> String? = nil,
  difference: @autoclosure () -> String? = nil,
  mismatchedExitConditionDescription: @autoclosure () -> String? = nil,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<Void, any Error> {
  lazy var expression = expression()

  // If the expression being evaluated is a negation (!x instead of x), flip
  // the condition here so that we evaluate it in the correct sense.
  var condition = condition
  let isNegated = (negationCount + 1).isMultiple(of: 2)
  if isNegated {
    condition = !condition
  }

  // Capture the correct expression in the expectation.
  if !condition {
    if let expressionWithCapturedRuntimeValues = expressionWithCapturedRuntimeValues() {
      expression = expressionWithCapturedRuntimeValues
    }
    if isNegated || expression.runtimeValue == nil {
      expression = expression.capturingRuntimeValues(condition)
    }
  }

  // Post an event for the expectation regardless of whether or not it passed.
  // If the current event handler is not configured to handle events of this
  // kind, this event is discarded.
  func makeExpectation() -> Expectation {
    Expectation(evaluatedExpression: expression, isPassing: condition, isRequired: isRequired, sourceLocation: sourceLocation())
  }
  if _slowPath(Configuration.deliverExpectationCheckedEvents) {
    let expectation = makeExpectation()
    Event.post(.expectationChecked(expectation))
  }

  // Early exit if the expectation passed.
  if _fastPath(condition) {
    return .success(())
  }

  // Since this expectation failed, populate its optional fields which are
  // only evaluated and included lazily upon failure.
  var expectation = makeExpectation()
  expectation.mismatchedErrorDescription = mismatchedErrorDescription()
  expectation.differenceDescription = difference()
  expectation.mismatchedExitConditionDescription = mismatchedExitConditionDescription()

  // Ensure the backtrace is captured here so it has fewer extraneous frames
  // from the testing framework which aren't relevant to the user.
  let backtrace = Backtrace.current()
  let issue = Issue(kind: .expectationFailed(expectation), comments: comments(), sourceContext: .init(backtrace: backtrace, sourceLocation: expectation.sourceLocation))
  issue.record()

  return .failure(ExpectationFailedError(expectation: expectation))
}

public nonisolated(nonsending) func __checkValueAsync(
  _ condition: Bool,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  expressionWithCapturedRuntimeValues: @autoclosure () -> __Expression? = nil,
  mismatchedErrorDescription: @autoclosure () -> String? = nil,
  difference: @autoclosure () -> String? = nil,
  mismatchedExitConditionDescription: @autoclosure () -> String? = nil,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async -> Result<Void, any Error> {
  __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expressionWithCapturedRuntimeValues(),
    mismatchedErrorDescription: mismatchedErrorDescription(),
    difference: difference(),
    mismatchedExitConditionDescription: mismatchedExitConditionDescription(),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

// MARK: - Binary operators

/// Call a binary operator, passing the left-hand and right-hand arguments.
///
/// - Parameters:
///   - lhs: The left-hand argument to `op`.
///   - op: The binary operator to call.
///   - rhs: The right-hand argument to `op`. This closure may be invoked zero
///     or one time, but not twice or more.
///
/// - Returns: A tuple containing the result of calling `op` and the value of
///   `rhs` (or `nil` if it was not evaluated.)
///
/// - Throws: Whatever is thrown by `op`.
private func _callBinaryOperator<T, U, R, E>(
  _ lhs: T,
  _ op: (T, () throws(E) -> U) throws(E) -> R,
  _ rhs: () throws(E) -> U
) throws(E) -> (result: R, rhs: U?) {
  // The compiler normally doesn't allow a nonescaping closure to call another
  // nonescaping closure, but our use cases are safe (e.g. `true && false`) and
  // we cannot force one function or the other to be escaping. Use
  // withoutActuallyEscaping() to tell the compiler that what we're doing is
  // okay. SEE: https://github.com/swiftlang/swift-evolution/blob/main/proposals/0176-enforce-exclusive-access-to-memory.md#restrictions-on-recursive-uses-of-non-escaping-closures
  var rhsValue: U?
  let result: R = try withoutActuallyEscaping(rhs) { rhs throws(E) in
    try op(lhs, { () throws(E) in
      if rhsValue == nil {
        rhsValue = try rhs()
      }
      return rhsValue!
    })
  }
  return (result, rhsValue)
}

/// Call a binary operator, passing the left-hand and right-hand arguments.
///
/// - Parameters:
///   - lhs: The left-hand argument to `op`.
///   - op: The binary operator to call.
///   - rhs: The right-hand argument to `op`. This closure may be invoked zero
///     or one time, but not twice or more.
///
/// - Returns: A tuple containing the result of calling `op` and the value of
///   `rhs` (or `nil` if it was not evaluated.)
///
/// - Throws: Whatever is thrown by `op`.
private nonisolated(nonsending) func _callBinaryOperator<T, U, R, E>(
  _ lhs: T,
  _ op: nonisolated(nonsending) (T, nonisolated(nonsending) () async throws(E) -> U) async throws(E) -> R,
  _ rhs: nonisolated(nonsending) /* @call(once) */ @escaping () async throws(E) -> U
) async throws(E) -> (result: R, rhs: U?) {
  var rhsValue: U?
  let result = try await op(lhs, { () throws(E) in
    if rhsValue == nil {
      rhsValue = try await rhs()
    }
    return rhsValue!
  })
  return (result, rhsValue)
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used by binary operators such as `>`:
///
/// ```swift
/// #expect(2 > 1)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
@_disfavoredOverload public func __checkBinaryOperation<T, U, E>(
  _ lhs: T, _ op: (T, () throws(E) -> U) throws(E) -> Bool, _ rhs: @autoclosure () throws(E) -> U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> {
  let (condition, rhs) = try _callBinaryOperator(lhs, op, rhs)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, rhs),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used by binary operators such as `>`:
///
/// ```swift
/// #expect(2 > 1)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
@_disfavoredOverload public nonisolated(nonsending) func __checkBinaryOperationAsync<T, U, E>(
  _ lhs: T, _ op: nonisolated(nonsending) (T, nonisolated(nonsending) () async throws(E) -> U) async throws(E) -> Bool, _ rhs: nonisolated(nonsending) /* @call(once) */ @escaping @autoclosure () async throws(E) -> U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> {
  let (condition, rhs) = try await _callBinaryOperator(lhs, op, rhs)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, rhs),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

#if hasFeature(Embedded)
/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used by binary operators such as `>` when the operands
/// conform to ``CustomTestStringConvertible`` in Embedded Swift.
///
/// ```swift
/// #expect(2 > 1)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkBinaryOperation<T, U, E>(
  _ lhs: T, _ op: (T, () throws(E) -> U) throws(E) -> Bool, _ rhs: @autoclosure () throws(E) -> U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> where T: CustomTestStringConvertible, U: CustomTestStringConvertible {
  let (condition, rhs) = try _callBinaryOperator(lhs, op, rhs)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, rhs),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used by binary operators such as `>` when the operands
/// conform to ``CustomTestStringConvertible`` in Embedded Swift.
///
/// ```swift
/// #expect(2 > 1)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkBinaryOperationAsync<T, U, E>(
  _ lhs: T, _ op: nonisolated(nonsending) (T, nonisolated(nonsending) () async throws(E) -> U) async throws(E) -> Bool, _ rhs: nonisolated(nonsending) /* @call(once) */ @escaping @autoclosure () async throws(E) -> U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> where T: CustomTestStringConvertible, U: CustomTestStringConvertible {
  let (condition, rhs) = try await _callBinaryOperator(lhs, op, rhs)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, rhs),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}
#endif

#if !hasFeature(Embedded)
// MARK: - Function calls

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used by function calls:
///
/// ```swift
/// #expect(x.update(i))
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
@_disfavoredOverload
public func __checkFunctionCall<T, each U, E>(
  _ lhs: T, calling functionCall: (T, repeat each U) throws(E) -> Bool, _ arguments: repeat each U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> {
  let condition = try functionCall(lhs, repeat each arguments)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, repeat each arguments),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used by function calls:
///
/// ```swift
/// #expect(x.update(i))
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
@_disfavoredOverload
public nonisolated(nonsending) func __checkFunctionCallAsync<T, each U, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, repeat each U) async throws(E) -> Bool, _ arguments: repeat each U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> {
  let condition = try await functionCall(lhs, repeat each arguments)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, repeat each arguments),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

#if !SWT_FIXED_122011759
/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkFunctionCall<T, Arg0, E>(
  _ lhs: T, calling functionCall: (T, Arg0) throws(E) -> Bool, _ argument0: Arg0,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> {
  let condition = try functionCall(lhs, argument0)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, argument0),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, Arg0) async throws(E) -> Bool, _ argument0: Arg0,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> {
  let condition = try await functionCall(lhs, argument0)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, argument0),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkFunctionCall<T, Arg0, Arg1, E>(
  _ lhs: T, calling functionCall: (T, Arg0, Arg1) throws(E) -> Bool, _ argument0: Arg0, _ argument1: Arg1,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> {
  let condition = try functionCall(lhs, argument0, argument1)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, argument0, argument1),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, Arg1, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, Arg0, Arg1) async throws(E) -> Bool, _ argument0: Arg0, _ argument1: Arg1,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> {
  let condition = try await functionCall(lhs, argument0, argument1)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, argument0, argument1),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkFunctionCall<T, Arg0, Arg1, Arg2, E>(
  _ lhs: T, calling functionCall: (T, Arg0, Arg1, Arg2) throws(E) -> Bool, _ argument0: Arg0, _ argument1: Arg1, _ argument2: Arg2,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> {
  let condition = try functionCall(lhs, argument0, argument1, argument2)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, argument0, argument1, argument2),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, Arg1, Arg2, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, Arg0, Arg1, Arg2) async throws(E) -> Bool, _ argument0: Arg0, _ argument1: Arg1, _ argument2: Arg2,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> {
  let condition = try await functionCall(lhs, argument0, argument1, argument2)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, argument0, argument1, argument2),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkFunctionCall<T, Arg0, Arg1, Arg2, Arg3, E>(
  _ lhs: T, calling functionCall: (T, Arg0, Arg1, Arg2, Arg3) throws(E) -> Bool, _ argument0: Arg0, _ argument1: Arg1, _ argument2: Arg2, _ argument3: Arg3,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> {
  let condition = try functionCall(lhs, argument0, argument1, argument2, argument3)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, argument0, argument1, argument2, argument3),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, Arg1, Arg2, Arg3, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, Arg0, Arg1, Arg2, Arg3) async throws(E) -> Bool, _ argument0: Arg0, _ argument1: Arg1, _ argument2: Arg2, _ argument3: Arg3,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> {
  let condition = try await functionCall(lhs, argument0, argument1, argument2, argument3)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, argument0, argument1, argument2, argument3),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}
#endif

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used by function calls where the arguments are all `inout`:
///
/// ```swift
/// #expect(x.update(&i))
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkInoutFunctionCall<T, /*each*/ U, E>(
  _ lhs: T, calling functionCall: (T, inout /*repeat each*/ U) throws(E) -> Bool, _ arguments: inout /*repeat each*/ U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> {
  let condition = try functionCall(lhs, /*repeat each*/ &arguments)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, /*repeat each*/ arguments),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used by function calls where the arguments are all `inout`:
///
/// ```swift
/// #expect(x.update(&i))
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkInoutFunctionCallAsync<T, /*each*/ U, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, inout /*repeat each*/ U) async throws(E) -> Bool, _ arguments: inout /*repeat each*/ U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> {
  let condition = try await functionCall(lhs, /*repeat each*/ &arguments)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, /*repeat each*/ arguments),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

// MARK: - Function calls returning optionals

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values produced from
/// expanded function calls:
///
/// ```swift
/// let z = try #require(x.update(i))
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
@_disfavoredOverload
public func __checkFunctionCall<T, each U, R, E>(
  _ lhs: T, calling functionCall: (T, repeat each U) throws(E) -> R?, _ arguments: repeat each U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> {
  let optionalValue = try functionCall(lhs, repeat each arguments)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, repeat each arguments),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values produced from
/// expanded function calls:
///
/// ```swift
/// let z = try #require(x.update(i))
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
@_disfavoredOverload
public nonisolated(nonsending) func __checkFunctionCallAsync<T, each U, R, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, repeat each U) async throws(E) -> R?, _ arguments: repeat each U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> {
  let optionalValue = try await functionCall(lhs, repeat each arguments)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, repeat each arguments),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

#if !SWT_FIXED_122011759
/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkFunctionCall<T, Arg0, R, E>(
  _ lhs: T, calling functionCall: (T, Arg0) throws(E) -> R?, _ argument0: Arg0,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> {
  let optionalValue = try functionCall(lhs, argument0)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, argument0),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, R, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, Arg0) async throws(E) -> R?, _ argument0: Arg0,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> {
  let optionalValue = try await functionCall(lhs, argument0)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, argument0),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkFunctionCall<T, Arg0, Arg1, R, E>(
  _ lhs: T, calling functionCall: (T, Arg0, Arg1) throws(E) -> R?, _ argument0: Arg0, _ argument1: Arg1,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> {
  let optionalValue = try functionCall(lhs, argument0, argument1)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, argument0, argument1),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, Arg1, R, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, Arg0, Arg1) async throws(E) -> R?, _ argument0: Arg0, _ argument1: Arg1,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> {
  let optionalValue = try await functionCall(lhs, argument0, argument1)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, argument0, argument1),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkFunctionCall<T, Arg0, Arg1, Arg2, R, E>(
  _ lhs: T, calling functionCall: (T, Arg0, Arg1, Arg2) throws(E) -> R?, _ argument0: Arg0, _ argument1: Arg1, _ argument2: Arg2,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> {
  let optionalValue = try functionCall(lhs, argument0, argument1, argument2)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, argument0, argument1, argument2),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, Arg1, Arg2, R, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, Arg0, Arg1, Arg2) async throws(E) -> R?, _ argument0: Arg0, _ argument1: Arg1, _ argument2: Arg2,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> {
  let optionalValue = try await functionCall(lhs, argument0, argument1, argument2)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, argument0, argument1, argument2),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkFunctionCall<T, Arg0, Arg1, Arg2, Arg3, R, E>(
  _ lhs: T, calling functionCall: (T, Arg0, Arg1, Arg2, Arg3) throws(E) -> R?, _ argument0: Arg0, _ argument1: Arg1, _ argument2: Arg2, _ argument3: Arg3,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> {
  let optionalValue = try functionCall(lhs, argument0, argument1, argument2, argument3)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, argument0, argument1, argument2, argument3),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload works around a bug in variadic generics that may cause a
/// miscompile when an argument to a function is a C string converted from a
/// Swift string (e.g. the arguments to `fopen("/file/path", "wb")`.)
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkFunctionCallAsync<T, Arg0, Arg1, Arg2, Arg3, R, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, Arg0, Arg1, Arg2, Arg3) async throws(E) -> R?, _ argument0: Arg0, _ argument1: Arg1, _ argument2: Arg2, _ argument3: Arg3,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> {
  let optionalValue = try await functionCall(lhs, argument0, argument1, argument2, argument3)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, argument0, argument1, argument2, argument3),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}
#endif

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values produced from
/// expanded function calls where the arguments are all `inout`:
///
/// ```swift
/// let z = try #require(x.update(&i))
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkInoutFunctionCall<T, /*each*/ U, R, E>(
  _ lhs: T, calling functionCall: (T, inout /*repeat each*/ U) throws(E) -> R?, _ arguments: inout /*repeat each*/ U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<R, any Error> {
  let optionalValue = try functionCall(lhs, /*repeat each*/ &arguments)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, /*repeat each*/ arguments),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values produced from
/// expanded function calls where the arguments are all `inout`:
///
/// ```swift
/// let z = try #require(x.update(&i))
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkInoutFunctionCallAsync<T, /*each*/ U, R, E>(
  _ lhs: T, calling functionCall: nonisolated(nonsending) (T, inout /*repeat each*/ U) async throws(E) -> R?, _ arguments: inout /*repeat each*/ U,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<R, any Error> {
  let optionalValue = try await functionCall(lhs, /*repeat each*/ &arguments)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, /*repeat each*/ arguments),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

// MARK: - Property access

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used by property accesses:
///
/// ```swift
/// #expect(x.isFoodTruck)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkPropertyAccess<T, E>(
  _ lhs: T, getting memberAccess: (T) throws(E) -> Bool,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<Void, any Error> {
  let condition = try memberAccess(lhs)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, condition),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used by property accesses:
///
/// ```swift
/// #expect(x.isFoodTruck)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkPropertyAccessAsync<T, E>(
  _ lhs: T, getting memberAccess: nonisolated(nonsending) (T) async throws(E) -> Bool,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<Void, any Error> {
  let condition = try await memberAccess(lhs)
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, lhs, condition),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values produced from
/// expanded property accesses:
///
/// ```swift
/// let z = try #require(x.nearestFoodTruck)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkPropertyAccess<T, U, E>(
  _ lhs: T, getting memberAccess: (T) throws(E) -> U?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<U, any Error> {
  let optionalValue = try memberAccess(lhs)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, optionalValue as U??),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values produced from
/// expanded property accesses:
///
/// ```swift
/// let z = try #require(x.nearestFoodTruck)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkPropertyAccessAsync<T, U, E>(
  _ lhs: T, getting memberAccess: nonisolated(nonsending) (T) async throws(E) -> U?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<U, any Error> {
  let optionalValue = try await memberAccess(lhs)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs, optionalValue as U??),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used for `v is T` expressions.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkCast<V, T>(
  _ value: V,
  is _: T.Type,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<Void, any Error> {
  let condition = value is T
  return __checkValue(
    condition,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(condition, value, type(of: value as Any)),
    difference: nil,
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used for `v is T` expressions.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkCastAsync<V, T>(
  _ value: V,
  is type: T.Type,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async -> Result<Void, any Error> {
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

// MARK: - Optional unwrapping

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values:
///
/// ```swift
/// let x: Int? = ...
/// let y = try #require(x)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkValue<T>(
  _ optionalValue: T?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  expressionWithCapturedRuntimeValues: @autoclosure () -> __Expression? = nil,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<T, any Error> {
  // The double-optional below is because capturingRuntimeValue() takes optional
  // values and interprets nil as "no value available". Rather, if optionalValue
  // is `nil`, we want to actually store `nil` as the expression's evaluated
  // value. The outer optional satisfies the generic constraint of
  // capturingRuntimeValue(), and the inner optional represents the actual value
  // (`nil`) that will be captured.
  __checkValue(
    optionalValue != nil,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: (expressionWithCapturedRuntimeValues() ?? expression()).capturingRuntimeValues(optionalValue as T??),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  ).map {
    unsafe optionalValue.unsafelyUnwrapped
  }
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values:
///
/// ```swift
/// let x: Int? = ...
/// let y = try #require(x)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkValueAsync<T>(
  _ optionalValue: T?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  expressionWithCapturedRuntimeValues: @autoclosure () -> __Expression? = nil,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async -> Result<T, any Error> {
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

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values using the `??`
/// operator:
///
/// ```swift
/// let x: Int? = ...
/// let y: Int? = ...
/// let z = try #require(x ?? y)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
@_disfavoredOverload public func __checkBinaryOperation<T, E>(
  _ lhs: T?, _ op: (T?, () throws(E) -> T?) throws(E) -> T?, _ rhs: @autoclosure () throws(E) -> T?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<T, any Error> {
  let (optionalValue, rhs) = try _callBinaryOperator(lhs, op, rhs)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs as T??, rhs as T??),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values using the `??`
/// operator:
///
/// ```swift
/// let x: Int? = ...
/// let y: Int? = ...
/// let z = try #require(x ?? y)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
@_disfavoredOverload public nonisolated(nonsending) func __checkBinaryOperationAsync<T, E>(
  _ lhs: T?, _ op: nonisolated(nonsending) (T?, nonisolated(nonsending) () async throws(E) -> T?) async throws(E) -> T?, _ rhs: nonisolated(nonsending) /* @call(once) */ @escaping @autoclosure () async throws(E) -> T?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<T, any Error> {
  let (optionalValue, rhs) = try await _callBinaryOperator(lhs, op, rhs)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs as T??, rhs as T??),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

#if hasFeature(Embedded)
/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values using the `??`
/// operator when the value's type conforms to ``CustomTestStringConvertible``
/// in Embedded Swift:
///
/// ```swift
/// let x: Int? = ...
/// let y: Int? = ...
/// let z = try #require(x ?? y)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkBinaryOperation<T, E>(
  _ lhs: T?, _ op: (T?, () throws(E) -> T?) throws(E) -> T?, _ rhs: @autoclosure () throws(E) -> T?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) throws(E) -> Result<T, any Error> where T: CustomTestStringConvertible {
  let (optionalValue, rhs) = try _callBinaryOperator(lhs, op, rhs)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs as T??, rhs as T??),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used to conditionally unwrap optional values using the `??`
/// operator when the value's type conforms to ``CustomTestStringConvertible``
/// in Embedded Swift:
///
/// ```swift
/// let x: Int? = ...
/// let y: Int? = ...
/// let z = try #require(x ?? y)
/// ```
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkBinaryOperationAsync<T, E>(
  _ lhs: T?, _ op: nonisolated(nonsending) (T?, nonisolated(nonsending) () async throws(E) -> T?) async throws(E) -> T?, _ rhs: nonisolated(nonsending) /* @call(once) */ @escaping @autoclosure () async throws(E) -> T?,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async throws(E) -> Result<T, any Error> where T: CustomTestStringConvertible {
  let (optionalValue, rhs) = try await _callBinaryOperator(lhs, op, rhs)
  return __checkValue(
    optionalValue,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, lhs as T??, rhs as T??),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}
#endif

#if !hasFeature(Embedded)
/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used for `v as? T` expressions.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkCast<V, T>(
  _ value: V,
  as _: T.Type,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<T, any Error> {
  // NOTE: this call to __checkValue() does not go through the optional
  // bottleneck because we do not want to capture the nil value on failure (it
  // looks odd in test output.)
  let optionalValue = value as? T
  return __checkValue(
    optionalValue != nil,
    expression: expression(),
    negationCount: negationCount,
    expressionWithCapturedRuntimeValues: expression().capturingRuntimeValues(optionalValue, value, type(of: value as Any)),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  ).map {
    unsafe optionalValue.unsafelyUnwrapped
  }
}

/// Check that an expectation has passed after a condition has been evaluated
/// and throw an error if it failed.
///
/// This overload is used for `v as? T` expressions.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkCastAsync<V, T>(
  _ value: V,
  as type: T.Type,
  expression: @autoclosure () -> __Expression,
  negationCount: Int = 0,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<T, any Error> {
  __checkCast(
    value,
    as: type,
    expression: expression(),
    negationCount: negationCount,
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}
#endif

// MARK: - Matching errors by type

/// Check that an expression always throws an error.
///
/// This overload is used for `#expect(throws:) { }` invocations that take error
/// types. It is disfavored so that `#expect(throws: Never.self)` preferentially
/// returns `Void`.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkClosureCall<E>(
  throws errorType: E.Type,
  performing body: () throws -> some Any,
  expression: @autoclosure () -> __Expression,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<E?, any Error> where E: Error {
  if errorType == Never.self {
    __checkClosureCall(
      throws: Never.self,
      performing: body,
      expression: expression(),
      comments: comments(),
      isRequired: isRequired,
      sourceLocation: sourceLocation()
    ).map { _ in nil }
  } else {
    __checkClosureCall(
      performing: body,
      throws: { $0 is E },
      mismatchExplanation: { "expected error of type \(errorType), but \(_description(of: $0)) was thrown instead" },
      expression: expression(),
      comments: comments(),
      isRequired: isRequired,
      sourceLocation: sourceLocation()
    ).map { $0 as? E }
  }
}

/// Check that an expression always throws an error.
///
/// This overload is used for `await #expect(throws:) { }` invocations that take
/// error types. It is disfavored so that `#expect(throws: Never.self)`
/// preferentially returns `Void`.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkClosureCall<E>(
  throws errorType: E.Type,
  performing body: () async throws -> sending some Any,
  expression: @autoclosure () -> __Expression,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async -> Result<E?, any Error> where E: Error {
  if errorType == Never.self {
    await __checkClosureCall(
      throws: Never.self,
      performing: body,
      expression: expression(),
      comments: comments(),
      isRequired: isRequired,
      sourceLocation: sourceLocation()
    ).map { _ in nil }
  } else {
    await __checkClosureCall(
      performing: body,
      throws: { $0 is E },
      mismatchExplanation: { "expected error of type \(errorType), but \(_description(of: $0)) was thrown instead" },
      expression: expression(),
      comments: comments(),
      isRequired: isRequired,
      sourceLocation: sourceLocation()
    ).map { $0 as? E }
  }
}

// MARK: - Matching Never.self

/// Check that an expression never throws an error.
///
/// This overload is used for `#expect(throws: Never.self) { }`. It cannot be
/// implemented directly in terms of the other overloads because it checks for
/// the _absence_ of an error rather than an error that matches some predicate.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkClosureCall(
  throws _: Never.Type,
  performing body: () throws -> some Any,
  expression: @autoclosure () -> __Expression,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<Void, any Error> {
  var success = true
  var expressionWithCaptures: __Expression? = nil
  var mismatchExplanationValue: String? = nil
  do {
    _ = try body()
  } catch {
    success = false
    expressionWithCaptures = expression().capturingRuntimeValues(error as any Error)
    mismatchExplanationValue = "an error was thrown when none was expected: \(_description(of: error))"
  }

  return __checkValue(
    success,
    expression: expression(),
    expressionWithCapturedRuntimeValues: expressionWithCaptures,
    mismatchedErrorDescription: mismatchExplanationValue,
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  ).map { _ in }
}

/// Check that an expression never throws an error.
///
/// This overload is used for `await #expect(throws: Never.self) { }`. It cannot
/// be implemented directly in terms of the other overloads because it checks
/// for the _absence_ of an error rather than an error that matches some
/// predicate.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkClosureCall(
  throws _: Never.Type,
  performing body: () async throws -> sending some Any,
  expression: @autoclosure () -> __Expression,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async -> Result<Void, any Error> {
  var success = true
  var expressionWithCaptures: __Expression? = nil
  var mismatchExplanationValue: String? = nil
  do {
    _ = try await body()
  } catch {
    success = false
    expressionWithCaptures = expression().capturingRuntimeValues(error as any Error)
    mismatchExplanationValue = "an error was thrown when none was expected: \(_description(of: error))"
  }

  return __checkValue(
    success,
    expression: expression(),
    expressionWithCapturedRuntimeValues: expressionWithCaptures,
    mismatchedErrorDescription: mismatchExplanationValue,
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  ).map { _ in }
}

// MARK: - Matching instances of equatable errors

/// Check that an expression always throws an error.
///
/// This overload is used for `#expect(throws:) { }` invocations that take error
/// instances.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkClosureCall<E>(
  throws error: E,
  performing body: () throws -> some Any,
  expression: @autoclosure () -> __Expression,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<E?, any Error> where E: Error & Equatable {
  __checkClosureCall(
    performing: body,
    throws: { true == (($0 as? E) == error) },
    mismatchExplanation: { "expected error \(_description(of: error)), but \(_description(of: $0)) was thrown instead" },
    expression: expression(),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  ).map { $0 as? E }
}

/// Check that an expression always throws an error.
///
/// This overload is used for `await #expect(throws:) { }` invocations that take
/// error instances.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkClosureCall<E>(
  throws error: E,
  performing body: () async throws -> sending some Any,
  expression: @autoclosure () -> __Expression,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async -> Result<E?, any Error> where E: Error & Equatable {
  await __checkClosureCall(
    performing: body,
    throws: { true == (($0 as? E) == error) },
    mismatchExplanation: { "expected error \(_description(of: error)), but \(_description(of: $0)) was thrown instead" },
    expression: expression(),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  ).map { $0 as? E }
}

// MARK: - Arbitrary error matching

/// Check that an expression always throws an error.
///
/// This overload is used for `#expect { } throws: { }` invocations.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public func __checkClosureCall<R>(
  performing body: () throws -> R,
  throws errorMatcher: (any Error) throws -> Bool,
  mismatchExplanation: ((any Error) -> String)? = nil,
  expression: @autoclosure () -> __Expression,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) -> Result<(any Error)?, any Error> {
  var errorMatches = false
  var mismatchExplanationValue: String? = nil
  var expressionWithCaptures: __Expression? = nil
  var caughtError: (any Error)?
  do {
    let result = try body()

    var explanation = "an error was expected but none was thrown"
    if R.self != Void.self {
      explanation += " and \"\(result)\" was returned"
    }
    mismatchExplanationValue = explanation
  } catch {
    caughtError = error
    expressionWithCaptures = expression().capturingRuntimeValues(error as any Error)
    let secondError = Issue.withErrorRecording(at: sourceLocation()) {
      errorMatches = try errorMatcher(error)
    }
    if let secondError {
      mismatchExplanationValue = "a second error \(_description(of: secondError)) was thrown when checking error \(_description(of: error))"
    } else if !errorMatches {
      mismatchExplanationValue = mismatchExplanation?(error) ?? "unexpected error \(_description(of: error)) was thrown"
    }
  }

  return __checkValue(
    errorMatches,
    expression: expression(),
    expressionWithCapturedRuntimeValues: expressionWithCaptures,
    mismatchedErrorDescription: mismatchExplanationValue,
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  ).map { caughtError }
}

/// Check that an expression always throws an error.
///
/// This overload is used for `await #expect { } throws: { }` invocations.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkClosureCall<R>(
  performing body: () async throws -> sending R,
  throws errorMatcher: (any Error) async throws -> Bool,
  mismatchExplanation: ((any Error) -> String)? = nil,
  expression: @autoclosure () -> __Expression,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async -> Result<(any Error)?, any Error> {
  var errorMatches = false
  var mismatchExplanationValue: String? = nil
  var expressionWithCaptures: __Expression? = nil
  var caughtError: (any Error)?
  do {
    let result = try await body()

    var explanation = "an error was expected but none was thrown"
    if R.self != Void.self {
      explanation += " and \"\(result)\" was returned"
    }
    mismatchExplanationValue = explanation
  } catch {
    caughtError = error
    expressionWithCaptures = expression().capturingRuntimeValues(error as any Error)
    let secondError = await Issue.withErrorRecording(at: sourceLocation()) {
      errorMatches = try await errorMatcher(error)
    }
    if let secondError {
      mismatchExplanationValue = "a second error \(_description(of: secondError)) was thrown when checking error \(_description(of: error))"
    } else if !errorMatches {
      mismatchExplanationValue = mismatchExplanation?(error) ?? "unexpected error \(_description(of: error)) was thrown"
    }
  }

  return __checkValue(
    errorMatches,
    expression: expression(),
    expressionWithCapturedRuntimeValues: expressionWithCaptures,
    mismatchedErrorDescription: mismatchExplanationValue,
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  ).map { caughtError }
}

// MARK: - Exit tests

#if !SWT_NO_EXIT_TESTS
/// Check that an expression always exits (terminates the current process) with
/// a given status.
///
/// This overload is used for `await #expect(processExitsWith:) { }` invocations
/// that do not capture any state.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkClosureCall(
  identifiedBy exitTestID: (UInt64, UInt64, UInt64, UInt64),
  processExitsWith expectedExitCondition: ExitTest.Condition,
  observing observedValues: [any PartialKeyPath<ExitTest.Result> & Sendable] = [],
  performing _: @convention(c) () -> Void,
  expression: @autoclosure () -> __Expression,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async -> Result<ExitTest.Result?, any Error> {
  await callExitTest(
    identifiedBy: exitTestID,
    encodingCapturedValues: (),
    processExitsWith: expectedExitCondition,
    observing: observedValues,
    expression: expression(),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}

/// Check that an expression always exits (terminates the current process) with
/// a given status.
///
/// This overload is used for `await #expect(processExitsWith:) { }` invocations
/// that capture some values with an explicit capture list.
///
/// - Warning: This function is used to implement the `#expect()` and
///   `#require()` macros. Do not call it directly.
public nonisolated(nonsending) func __checkClosureCall<each T>(
  identifiedBy exitTestID: (UInt64, UInt64, UInt64, UInt64),
  encodingCapturedValues capturedValues: (repeat each T),
  processExitsWith expectedExitCondition: ExitTest.Condition,
  observing observedValues: [any PartialKeyPath<ExitTest.Result> & Sendable] = [],
  performing _: @convention(c) () -> Void,
  expression: @autoclosure () -> __Expression,
  comments: @autoclosure () -> [Comment],
  isRequired: Bool,
  sourceLocation: @autoclosure () -> SourceLocation
) async -> Result<ExitTest.Result?, any Error> where repeat each T: Codable & Sendable {
  await callExitTest(
    identifiedBy: exitTestID,
    encodingCapturedValues: (repeat each capturedValues),
    processExitsWith: expectedExitCondition,
    observing: observedValues,
    expression: expression(),
    comments: comments(),
    isRequired: isRequired,
    sourceLocation: sourceLocation()
  )
}
#endif

// MARK: -

/// Generate a description of an error that includes its type name if not
/// already present.
///
/// - Parameters:
///   - error: The error to describe.
///
/// - Returns: A string equivalent to `String(describingForTest: error)` with
///   information about its type added if not already present.
private func _description(of error: any Error) -> String {
#if !hasFeature(Embedded)
  let errorDescription = "\"\(String(describingForTest: error))\""
  let errorType = type(of: error as Any)
  if errorDescription.contains(String(describingForTest: errorType)) {
    return errorDescription
  }
  return "\(errorDescription) of type \(errorType)"
#else
  String(describingForTest: error)
#endif
}
