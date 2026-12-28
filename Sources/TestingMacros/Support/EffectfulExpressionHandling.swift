//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

/// A structure containing sets of effect keywords from within a node and its
/// lexical context.
struct EffectKeywords {
  /// The set of effect keywords found within the node of interest.
  var withinNode: Set<Keyword> = []

  /// The set of effect keywords found within the lexical context of the node.
  var inLexicalContext: Set<Keyword> = []

  /// The set of all effect keywords represented by this instance.
  var all: Set<Keyword> {
    withinNode.union(inLexicalContext)
  }

  /// Whether or not this structure contains the given keyword in any position.
  ///
  /// - Parameters:
  ///   - keyword: The keyword of interest.
  ///
  /// - Returns: Whether or not `keyword` is in any of this structure's sets.
  func contains(_ keyword: Keyword) -> Bool {
    withinNode.contains(keyword) || inLexicalContext.contains(keyword)
  }
}

// MARK: - Finding effect keywords and expressions

extension EffectKeywords {
  /// Get the effect keyword corresponding to a given syntax node, if any.
  ///
  /// - Parameters:
  ///   - expr: The syntax node that may represent an effect expression.
  ///
  /// - Returns: The effect keyword corresponding to `expr`, if any.
  private static func _effectKeyword(for expr: ExprSyntax) -> Keyword? {
    switch expr.kind {
    case .tryExpr:
      return .try
    case .awaitExpr:
      return .await
    case .consumeExpr:
      return .consume
    case .borrowExpr:
      return .borrow
    case .unsafeExpr:
      return .unsafe
    default:
      return nil
    }
  }

  /// Determine how to descend further into a syntax node tree from a given node.
  ///
  /// - Parameters:
  ///   - node: The syntax node currently being walked.
  ///
  /// - Returns: Whether or not to descend into `node` and visit its children.
  private static func _continueKind(for node: Syntax) -> SyntaxVisitorContinueKind {
    switch node.kind {
    case .tryExpr, .awaitExpr, .consumeExpr, .borrowExpr, .unsafeExpr:
      // If this node represents an effect expression, look inside it for
      // additional such expressions.
      return .visitChildren
    case .closureExpr, .functionDecl:
      // Do not delve into closures or function declarations.
      return .skipChildren
    case .variableDecl:
      // Delve into variable declarations.
      return .visitChildren
    default:
      // Do not delve into declarations other than variables.
      if node.isProtocol((any DeclSyntaxProtocol).self) {
        return .skipChildren
      }
    }

    // Recurse into everything else.
    return .visitChildren
  }

  /// A syntax visitor class that looks for effect keywords in a given
  /// expression.
  private final class _EffectFinder: SyntaxAnyVisitor {
    /// The effect keywords discovered so far.
    var effectKeywords: Set<Keyword> = []

    override func visitAny(_ node: Syntax) -> SyntaxVisitorContinueKind {
      if let expr = node.as(ExprSyntax.self), let keyword = _effectKeyword(for: expr) {
        effectKeywords.insert(keyword)
      }

      return _continueKind(for: node)
    }
  }

  /// Find effect keywords in a syntax node and its lexical context.
  ///
  /// - Parameters:
  ///   - node: The node to inspect.
  ///   - context: The macro context in which the expression is being parsed.
  ///
  /// - Returns: A set of effect keywords such as `await` that are present in
  ///   `node` or in its lexical context.
  ///
  /// This function does not descend into function declarations or closure
  /// expressions because they represent distinct lexical contexts and their
  /// effects are uninteresting in the context of `node` unless they are called.
  static func find(within node: some SyntaxProtocol, in context: some MacroExpansionContext) -> Self {
    let effectFinder = _EffectFinder(viewMode: .sourceAccurate)
    effectFinder.walk(node)
    let withinNode = effectFinder.effectKeywords

    // The lexical context is ordered from innermost to outermost, and we are most
    // interested in keywords near the macro expansion, so don't use reversed().
    let result = context.lexicalContext.lazy
      .prefix { _continueKind(for: $0) == .visitChildren }
      .compactMap { $0.as(ExprSyntax.self) }
      .compactMap(_effectKeyword(for:))
    let inLexicalContext = Set(result)

    return Self(withinNode: withinNode, inLexicalContext: inLexicalContext)
  }
}

extension BidirectionalCollection<Syntax> {
  /// The suffix of syntax nodes in this collection which are effect
  /// expressions, such as those for `try` or `await`.
  var trailingEffectExpressions: some Collection<Syntax> {
    reversed()
      .prefix { node in
        // This could be simplified if/when swift-syntax introduces a protocol
        // which all effect expression syntax node types conform to.
        // See https://github.com/swiftlang/swift-syntax/issues/3040
        node.is(TryExprSyntax.self) || node.is(AwaitExprSyntax.self) || node.is(UnsafeExprSyntax.self)
      }
      .reversed()
  }
}

// MARK: - Bypassing effect keywords

extension ExprSyntaxProtocol {
  /// This expression, removing any effect keywords like `await` and any
  /// extra outer parentheses.
  var ignoringEffectKeywords: ExprSyntax {
    if let expr = self.as(TryExprSyntax.self) {
      return expr.expression.ignoringEffectKeywords
    } else if let expr = self.as(AwaitExprSyntax.self) {
      return expr.expression.ignoringEffectKeywords
    } else if let expr = self.as(ConsumeExprSyntax.self) {
      return expr.expression.ignoringEffectKeywords
    } else if let expr = self.as(BorrowExprSyntax.self) {
      return expr.expression.ignoringEffectKeywords
    } else if let expr = self.as(UnsafeExprSyntax.self) {
      return expr.expression.ignoringEffectKeywords
    } else if let expr = removeParentheses(from: ExprSyntax(self)) {
      return expr.ignoringEffectKeywords
    }
    return ExprSyntax(self)
  }
}

// MARK: - Inserting effect keywords/thunks

extension EffectKeywords {
  /// Make a function call expression to an effect thunk function provided by
  /// the testing library.
  ///
  /// - Parameters:
  ///   - thunkName: The unqualified name of the thunk function to call. This
  ///     token must be the name of a function in the `Testing` module.
  ///   - expr: The expression to thunk.
  ///
  /// - Returns: An expression representing a call to the function named
  ///   `thunkName`, passing `expr`.
  private static func _makeCallToEffectThunk(_ thunkName: TokenSyntax, passing expr: some ExprSyntaxProtocol) -> ExprSyntax {
    ExprSyntax(
      FunctionCallExprSyntax(
        calledExpression: MemberAccessExprSyntax(
          base: DeclReferenceExprSyntax(baseName: .identifier("Testing")),
          declName: DeclReferenceExprSyntax(baseName: thunkName)
        ),
        leftParen: .leftParenToken(),
        rightParen: .rightParenToken()
      ) {
        LabeledExprSyntax(expression: expr.trimmed)
      }
    )
  }

  /// Apply the effect keywords (e.g. `try` or `await`) represented by this
  /// instance to an expression using thunk functions provided by the testing
  /// library.
  ///
  /// - Parameters:
  ///   - expr: The expression to apply the keywords and thunk functions to.
  ///   - insertThunkCalls: Whether or not to also insert calls to thunks to
  ///     ensure the inserted keywords do not generate warnings. If you aren't
  ///     sure whether thunk calls are needed, pass `true`.
  ///
  /// - Returns: A copy of `expr` if no changes are needed, or an expression
  ///   that adds the keywords in `self` to `expr`.
  func apply(to expr: some ExprSyntaxProtocol, insertThunkCalls: Bool = true) -> ExprSyntax {
    Self.apply(self.all, to: expr, insertThunkCalls: insertThunkCalls)
  }

  /// Apply the given effect keywords (i.e. `try` and `await`) to an expression
  /// using thunk functions provided by the testing library.
  ///
  /// - Parameters:
  ///   - effectKeywords: The effect keywords to apply.
  ///   - expr: The expression to apply the keywords and thunk functions to.
  ///   - insertThunkCalls: Whether or not to also insert calls to thunks to
  ///     ensure the inserted keywords do not generate warnings. If you aren't
  ///     sure whether thunk calls are needed, pass `true`.
  ///
  /// - Returns: A copy of `expr` if no changes are needed, or an expression
  ///   that adds the keywords in `effectKeywords` to `expr`.
  static func apply(_ effectKeywords: Set<Keyword>, to expr: some ExprSyntaxProtocol, insertThunkCalls: Bool = true) -> ExprSyntax {
    let originalExpr = expr
    var expr = ExprSyntax(expr.trimmed)

    let needAwait = effectKeywords.contains(.await) && !expr.is(AwaitExprSyntax.self)
    let needTry = effectKeywords.contains(.try) && !expr.is(TryExprSyntax.self)
    let needUnsafe = effectKeywords.contains(.unsafe) && !expr.is(UnsafeExprSyntax.self)

    // First, add thunk function calls.
    if insertThunkCalls {
      if needAwait {
        expr = _makeCallToEffectThunk(.identifier("__requiringAwait"), passing: expr)
      }
      if needTry {
        expr = _makeCallToEffectThunk(.identifier("__requiringTry"), passing: expr)
      }
      if needUnsafe {
        expr = _makeCallToEffectThunk(.identifier("__requiringUnsafe"), passing: expr)
      }
    }

    // Then add keyword expressions. (We do this separately so we end up writing
    // `try await __r(__r(self))` instead of `try __r(await __r(self))` which is
    // less accepted by the compiler.)
    if needAwait {
      expr = ExprSyntax(
        AwaitExprSyntax(
          awaitKeyword: .keyword(.await, trailingTrivia: .space),
          expression: expr
        )
      )
    }
    if needTry {
      expr = ExprSyntax(
        TryExprSyntax(
          tryKeyword: .keyword(.try, trailingTrivia: .space),
          expression: expr
        )
      )
    }
    if needUnsafe {
      expr = ExprSyntax(
        UnsafeExprSyntax(
          unsafeKeyword: .keyword(.unsafe, trailingTrivia: .space),
          expression: expr
        )
      )
    }

    expr.leadingTrivia = originalExpr.leadingTrivia
    expr.trailingTrivia = originalExpr.trailingTrivia

    return expr
  }
}
