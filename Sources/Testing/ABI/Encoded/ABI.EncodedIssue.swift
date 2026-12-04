//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if !SWT_NO_ABI_JSON_SCHEMA
extension ABI {
  /// A type implementing the JSON encoding of ``Issue`` for the ABI entry point
  /// and event stream output.
  ///
  /// This type is not part of the public interface of the testing library. It
  /// assists in converting values to JSON; clients that consume this JSON are
  /// expected to write their own decoders.
  struct EncodedIssue<V>: Sendable where V: ABI.Version {
    /// An enumeration representing the level of severity of a recorded issue.
    ///
    /// For descriptions of individual cases, see ``Issue/Severity-swift.enum``.
    enum Severity: String, Sendable {
      case warning
      case error
    }

    /// The severity of this issue.
    ///
    /// Prior to 6.3, this is nil.
    ///
    /// @Metadata {
    ///   @Available(Swift, introduced: 6.3)
    ///   @Available(Xcode, introduced: 26.4)
    /// }
    var severity: Severity?

    /// If the issue is a failing issue.
    ///
    /// Prior to 6.3, this is nil.
    ///
    /// @Metadata {
    ///   @Available(Swift, introduced: 6.3)
    ///   @Available(Xcode, introduced: 26.4)
    /// }
    var isFailure: Bool?

    /// Whether or not this issue is known to occur.
    var isKnown: Bool

    /// A comment associated with the known issue, if any.
    ///
    /// If not nil, this is encoded as the value for `isKnown` field in the
    /// JSON schema.
    var knownIssueComment: String?

    /// The location in source where this issue occurred, if available.
    ///
    /// After 6.5, this field is always nil. Instead, sourceLocation is recorded
    /// in the parent Event structure.
    public var sourceLocation: EncodedSourceLocation<V>?

    /// The backtrace where this issue occurred, if available.
    ///
    /// - Warning: Backtraces are not yet part of the JSON schema.
    var _backtrace: EncodedBacktrace<V>?

    /// The error associated with this issue, if applicable.
    var error: EncodedError<V>?

    /// The expression associated with this issue, if applicable.
    var expression: EncodedExpression<V>?

    /// The actual and expected confirmation counts associated with this issue,
    /// if applicable.
    var confirmationMiscount: EncodedConfirmationMiscount<V>?

    /// The exceeded time limit associated with this issue, if applicable.
    var exceededTimeLimit: Double?

    init(encoding issue: borrowing Issue, in eventContext: borrowing Event.Context) {
      // >= v0
      isKnown = issue.isKnown
      sourceLocation = issue.sourceLocation.map { EncodedSourceLocation(encoding: $0) }

      // >= v6.3
      if V.versionNumber >= ABI.v6_3.versionNumber {
        severity = switch issue.severity {
        case .warning: .warning
        case .error: .error
        }
        isFailure = issue.isFailure
      }

      // >= v6.5
      if V.versionNumber >= ABI.v6_5.versionNumber {
        // SourceLocation is encoded in the parent Event structure instead
        sourceLocation = nil
        switch issue.kind {
        case .expectationFailed(let expectation):
          expression = EncodedExpression(encoding: expectation.evaluatedExpression)
        case .timeLimitExceeded(let components):
          exceededTimeLimit = Double(components.seconds)
        case .confirmationMiscounted(let actual, let expected):
          confirmationMiscount = EncodedConfirmationMiscount(encoding: (actual: actual, expected: expected))
        default:
          break
        }

        if let knownIssueContext = issue.knownIssueContext {
          knownIssueComment = knownIssueContext.comment?.rawValue
        }

        error = if let error = issue.error {
#if !hasFeature(Embedded)
          EncodedError(encoding: error)
#else
          EncodedError(encoding: error as any Error)
#endif
        } else {
          switch issue.kind {
          case .apiMisused:
            EncodedError(encoding: APIMisuseError(description: ""))
          case .system:
            EncodedError(encoding: SystemError(description: ""))
          case .knownIssueNotRecorded:
            EncodedError(domain: _knownIssueNotRecordedDomain)
          default:
            nil
          }
        }
      }

      // Experimental fields
      if V.includesExperimentalFields {
        if let backtrace = issue.sourceContext.backtrace {
          _backtrace = EncodedBacktrace(encoding: backtrace, in: eventContext)
        }
      }
    }
  }
}

/// Error domain for the specific kind of issue raised when a known issue
/// scope fails to match any issues.
/// ```
/// withKnownIssue { /* empty */ } // Known issue was not recorded
/// ```
private let _knownIssueNotRecordedDomain = "org.swift.testing.KnownIssueNotRecordedError"

// MARK: - Codable, JSON.Encodable

#if !SWT_NO_CODABLE
extension ABI.EncodedIssue: Codable {
  private enum _CodingKeys: String, CodingKey {
    case severity
    case isFailure
    case isKnown
    case sourceLocation
    case _backtrace
    case error
    case expression
    case exceededTimeLimit
    case confirmationMiscount
  }

  func encode(to encoder: any Encoder) throws(any Error) {
    try encoder.encodeJSONEncodableValue(self)
  }

  init(from decoder: any Decoder) throws(any Error) {
    let container = try decoder.container(keyedBy: _CodingKeys.self)

    severity = try container.decodeIfPresent(Severity.self, forKey: .severity)
    isFailure = try container.decodeIfPresent(Bool.self, forKey: .isFailure)

    // >= 6.5: isKnown is an optional field. Use knownIssueComment if present.
    //         Omit the field if isKnown is false.
    // <  6.5: isKnown is a required boolean field
    if V.versionNumber >= ABI.v6_5.versionNumber {
      if let knownIssueComment = try? container.decodeIfPresent(String.self, forKey: .isKnown) {
        isKnown = true
        self.knownIssueComment = knownIssueComment
      } else {
        isKnown = try container.decodeIfPresent(Bool.self, forKey: .isKnown) ?? false
      }
    } else {
      isKnown = try container.decode(Bool.self, forKey: .isKnown)
    }

    // >= 6.5: sourceLocation is provided in the parent Event
    if V.versionNumber < ABI.v6_5.versionNumber {
      sourceLocation = try container.decodeIfPresent(
        ABI.EncodedSourceLocation<V>.self, forKey: .sourceLocation)
    }
    _backtrace = try container.decodeIfPresent(ABI.EncodedBacktrace<V>.self, forKey: ._backtrace)
    error = try container.decodeIfPresent(ABI.EncodedError<V>.self, forKey: .error)
    expression = try container.decodeIfPresent(ABI.EncodedExpression<V>.self, forKey: .expression)
    exceededTimeLimit = try container.decodeIfPresent(Double.self, forKey: .exceededTimeLimit)
    confirmationMiscount = try container.decodeIfPresent(
      ABI.EncodedConfirmationMiscount<V>.self, forKey: .confirmationMiscount)
  }
}

extension ABI.EncodedIssue.Severity: Codable {
  func encode(to encoder: any Encoder) throws(any Error) {
    try encoder.encodeJSONEncodableValue(self)
  }
}
#endif

extension ABI.EncodedIssue: JSON.Encodable {
  func jsonValue(in context: borrowing JSON.EncodingContext) throws(JSON.EncodingError) -> JSON.Value {
    var result = [String: JSON.Value]()

    result["severity"] = severity?.rawValue.jsonValue(in: context)
    result["isFailure"] = isFailure?.jsonValue(in: context)

    // >= 6.5: isKnown is an optional field. Use knownIssueComment if present.
    //         Omit the field if isKnown is false.
    // <  6.5: isKnown is a required boolean field
    if V.versionNumber >= ABI.v6_5.versionNumber {
      if let knownIssueComment {
        result["isKnown"] = knownIssueComment.jsonValue(in: context)
      } else if isKnown {
        result["isKnown"] = isKnown.jsonValue(in: context)
      }
    } else {
      result["isKnown"] = isKnown.jsonValue(in: context)
    }

    result["sourceLocation"] = sourceLocation?.jsonValue(in: context)
    result["_backtrace"] = _backtrace?.jsonValue(in: context)
    result["error"] = error?.jsonValue(in: context)
    result["expression"] = expression?.jsonValue(in: context)
    result["exceededTimeLimit"] = exceededTimeLimit?.jsonValue(in: context)
    result["confirmationMiscount"] = try confirmationMiscount?.jsonValue(in: context)

    return .object(result)
  }
}

extension ABI.EncodedIssue.Severity: JSON.Encodable {}

// MARK: - Conversion to/from library types

extension Issue {
  /// Initialize an instance of this type from the given value.
  ///
  /// - Parameters:
  ///   - event: The encoded event to initialize this instance from.
  ///
  /// If `event` does not represent a recorded issue, the initializer returns
  /// `nil`.
  init?<V>(decoding event: ABI.EncodedEvent<V>) {
    guard let issue = event.issue else {
      return nil
    }
    self.init(decoding: issue)

    // >=6.5: sourceLocation moved from EncodedIssue to EncodedEvent, so the
    // above init will have a placeholder location.
    // Apply the sourceLocation from the event to fields on the decoded Issue.
    if let sourceLocation = event.sourceLocation.flatMap(SourceLocation.init) {
      if case .expectationFailed(var expectation) = kind {
        expectation.sourceLocation = sourceLocation
        kind = .expectationFailed(expectation)
      }
      self.sourceLocation = sourceLocation
    }

    if let comments = event.comments {
      self.comments += comments.map(Comment.init(rawValue:))
    }
    if sourceLocation == nil {
      sourceLocation = event.sourceLocation.flatMap(SourceLocation.init)
    }
  }

  /// Initialize an instance of this type from the given value.
  ///
  /// - Parameters:
  ///   - issue: The encoded issue to initialize this instance from.
  ///
  /// - Note: For higher fidelity, initialize the issue with an encoded event
  ///   representing a recorded issue rather than just the encoded issue.
  init?<V>(decoding issue: ABI.EncodedIssue<V>) {
    // >=6.5: EncodedIssue no longer has the source location, so the parent
    // EncodedEvent fills in the actual source location later.
    let sourceLocation = issue.sourceLocation.flatMap(SourceLocation.init)
      ?? (V.versionNumber >= ABI.v6_5.versionNumber ? .unknown : nil)

    let issueKind: Issue.Kind
    if let error = issue.error {
      switch error.domain {
      case APIMisuseError.domain:
        issueKind = .apiMisused
      case SystemError.domain:
        issueKind = .system
      case _knownIssueNotRecordedDomain:
        issueKind = .knownIssueNotRecorded
      default:
        issueKind = .errorCaught(error)
      }
    } else if let expression = issue.expression.flatMap(__Expression.init(decoding:)),
      let sourceLocation
    {
      let expectation = Expectation(
        evaluatedExpression: expression,
        isPassing: false,
        isRequired: false,
        sourceLocation: sourceLocation
      )
      issueKind = .expectationFailed(expectation)
    } else if let exceededTimeLimit = issue.exceededTimeLimit {
      let duration = Duration.seconds(exceededTimeLimit)
      issueKind = .timeLimitExceeded(timeLimitComponents: duration.components)
    } else if let miscount = issue.confirmationMiscount {
      issueKind = .confirmationMiscounted(actual: miscount.actual, expected: miscount.expected)
    } else {
      // TODO: improve fidelity of issue kind reporting (especially those without associated values)
      issueKind = .unconditional
    }

    let severity: Issue.Severity = switch issue.severity {
    case .warning:
      .warning
    case .error, nil:
      // Prior to 6.3, all Issues are errors
      .error
    }
#if !SWT_NO_BACKTRACE_SYMBOLICATION
    let backtrace = issue._backtrace.map { Backtrace(addresses: $0.symbolicatedAddresses.map { $0.address }) }
#else
    let backtrace = issue._backtrace.map { Backtrace(addresses: $0.addresses) }
#endif
    let sourceContext = SourceContext(backtrace: backtrace, sourceLocation: sourceLocation)
    self.init(
      kind: issueKind,
      severity: severity,
      comments: [],
      sourceContext: sourceContext
    )
    if issue.isKnown {
      let knownIssueComment = issue.knownIssueComment.map(Comment.init(rawValue:))
      self.knownIssueContext = Issue.KnownIssueContext(comment: knownIssueComment)
    }
  }
}
#endif
