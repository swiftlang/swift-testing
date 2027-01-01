//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

extension __Expression {
  /// Create an instance of this type representing a complete syntax node.
  ///
  /// - Parameters:
  ///   - syntaxNode: The complete syntax node (expression, declaration,
  ///     statement, etc.)
  ///
  /// - Returns: A new instance of this type.
  ///
  /// - Warning: This function is used to implement the `@Test`, `@Suite`,
  ///   `#expect()` and `#require()` macros. Do not call it directly.
  public static func __fromSyntaxNode(_ syntaxNode: String) -> Self {
    Self(syntaxNode)
  }

  /// Create an instance of this type representing a string literal.
  ///
  /// - Parameters:
  ///   - sourceCode: The source code representation of the string literal,
  ///     including leading and trailing punctuation.
  ///   - stringValue: The actual string value of the string literal
  ///
  /// - Returns: A new instance of this type.
  ///
  /// - Warning: This function is used to implement the `@Test`, `@Suite`,
  ///   `#expect()` and `#require()` macros. Do not call it directly.
  public static func __fromStringLiteral(_ sourceCode: String, _ stringValue: String) -> Self {
    Self(sourceCode)
  }

  /// Create an instance of this type representing a binary operation.
  ///
  /// - Parameters:
  ///   - lhs: The left-hand operand.
  ///   - op: The operator.
  ///   - rhs: The right-hand operand.
  ///
  /// - Returns: A new instance of this type.
  ///
  /// - Warning: This function is used to implement the `@Test`, `@Suite`,
  ///   `#expect()` and `#require()` macros. Do not call it directly.
  public static func __fromBinaryOperation(_ lhs: Self, _ op: String, _ rhs: Self) -> Self {
    return Self(
      "\(lhs) \(op) \(rhs)",
      subexpressions: [lhs, rhs]
    )
  }

  /// Create an instance of this type representing a function call.
  ///
  /// - Parameters:
  ///   - value: The value on which the member function is being invoked, if
  ///     any.
  ///   - functionName: The name of the member function.
  ///   - argumentLabel: Optionally, the argument label.
  ///   - argumentValue: The value of the argument to the function.
  ///
  /// - Returns: A new instance of this type.
  ///
  /// - Warning: This function is used to implement the `@Test`, `@Suite`,
  ///   `#expect()` and `#require()` macros. Do not call it directly.
  public static func __fromFunctionCall(_ value: Self?, _ functionName: String, _ arguments: (label: String?, value: Self)...) -> Self {
    var sourceCode = functionName
    if let value {
      sourceCode = "\(value.sourceCode).\(functionName)"
    }
    let argumentsSourceCode: String = arguments.lazy
      .map { label, value in
        if let label {
          "\(label): \(value.sourceCode)"
        } else {
          value.sourceCode
        }
      }.joined(separator: ", ")
    sourceCode = "\(sourceCode)(\(argumentsSourceCode))"

    return Self(
      sourceCode,
      subexpressions: Array(value) + arguments.map { $0.value }
    )
  }

  /// Create an instance of this type representing a property access.
  ///
  /// - Parameters:
  ///   - value: The value whose property was accessed.
  ///   - keyPath: The key path, relative to `value`, that was accessed, not
  ///     including a leading backslash or period.
  ///
  /// - Returns: A new instance of this type.
  ///
  /// - Warning: This function is used to implement the `@Test`, `@Suite`,
  ///   `#expect()` and `#require()` macros. Do not call it directly.
  public static func __fromPropertyAccess(_ value: Self, _ keyPath: Self) -> Self {
    Self(
      "\(value.sourceCode).\(keyPath.sourceCode)",
      subexpressions: [value, keyPath]
    )
  }

  /// Create an instance of this type representing a negated expression
  /// using the `!` operator..
  ///
  /// - Parameters:
  ///   - expression: The expression that was negated.
  ///   - isParenthetical: Whether or not `expression` was enclosed in
  ///     parentheses (and the `!` operator was outside it.) This argument
  ///     affects how this expression is represented as a string.
  ///
  /// - Returns: A new instance of this type.
  ///
  /// - Warning: This function is used to implement the `@Test`, `@Suite`,
  ///   `#expect()` and `#require()` macros. Do not call it directly.
  public static func __fromNegation(_ expression: Self, _ isParenthetical: Bool) -> Self {
    let sourceCode = if isParenthetical {
      "!(\(expression.sourceCode))"
    } else {
      "!\(expression.sourceCode)"
    }
    return Self(
      sourceCode,
      isNegated: true,
      subexpressions: [expression]
    )
  }

  /// Create an instance of this type representing an effect keyword expression
  /// such as `unsafe x()`.
  ///
  /// - Parameters:
  ///   - keyword: The effect keyword, such as `"unsafe"`.
  ///   - expression: The expression that was negated.
  ///
  /// - Returns: A new instance of this type.
  ///
  /// - Warning: This function is used to implement the `@Test`, `@Suite`,
  ///   `#expect()` and `#require()` macros. Do not call it directly.
  public static func __fromEffectKeyword(_ keyword: _const String, _ expression: Self) -> Self {
    Self(
      "\(keyword) \(expression.sourceCode)",
      isNegated: expression.isNegated,
      subexpressions: expression.subexpressions
    )
  }
}
