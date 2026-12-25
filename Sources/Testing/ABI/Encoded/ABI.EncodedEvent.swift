//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024–2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if !SWT_NO_ABI_JSON_SCHEMA
extension ABI {
  /// A type implementing the JSON encoding of ``Event`` for the ABI entry point
  /// and event stream output.
  ///
  /// You can use this type and its conformance to [`Codable`](https://developer.apple.com/documentation/swift/codable),
  /// when integrating the testing library with development tools. It is not
  /// part of the testing library's public interface.
  public struct EncodedEvent<V>: Sendable where V: ABI.Version {
    /// An enumeration describing the various kinds of event.
    ///
    /// Note that the set of encodable events is a subset of all events
    /// generated at runtime by the testing library.
    ///
    /// For descriptions of individual cases, see ``Event/Kind``.
    enum Kind: String, Sendable {
      case runStarted
      case testStarted
      case testCaseStarted
      case issueRecorded
      case valueAttached
      case testCaseEnded
      case testCaseCancelled
      case testEnded
      case testSkipped
      case testCancelled
      case runEnded

      /// Encodes an ``Event/Kind`` into an ``EncodedEvent/Kind``.
      ///
      /// Not all ``Event/Kind`` values map to an encoded kind value.
      init?(encoding kind: Event.Kind, in eventContext: borrowing Event.Context) {
        /// For all test cases of a given test, we emit the following set of
        /// events internally.
        ///
        /// ```
        /// testStarted
        /// testCaseStarted (for each case)
        /// ...
        /// testCaseEnded (for each case)
        /// ...
        /// testEnded
        /// ```
        ///
        /// For parameterized tests, this is what clients expect; the test
        /// itself has a distinct start/end from all the cases.
        ///
        /// For non-parameterized tests that are being reiterated, we treat
        /// iterations in the encoded event stream as equivalent to test cases,
        /// making the test _de facto_ parameterized over `iteration`.
        ///
        /// For non-parameterized tests with a single iteration, however,
        /// clients don't need a redundant `testCaseStarted`/`testCaseEnded` for
        /// a single case, so we elide it.
        ///
        /// - Note: When we formalize the JSON schema for test case IDs, we'll
        ///   likely want to salt them with the iteration number so that we can
        ///   distinguish different iterations in the event stream consumer.
        let emitTestCaseEvents = if let test = eventContext.test, !test.isSuite {
          if test.isParameterized {
            // A parameterized test, so it has test cases naturally.
            true
          } else if eventContext.iteration != nil {
            // A non-parameterized test that is being iterated. Each iteration
            // represents a de facto test case for this test.
            true
          } else {
            // A non-parameterized test that isn't going to be repeated; don't
            // bother to emit test case events.
            false
          }
        } else {
          // There isn't a test function, so test case events don't apply.
          false
        }

        switch kind {
        case .runStarted:
          self = .runStarted
        case .testStarted:
          self = .testStarted
        case .testCaseStarted:
          guard emitTestCaseEvents else {
            return nil
          }
          self = .testCaseStarted
        case .issueRecorded:
          self = .issueRecorded
        case .valueAttached:
          self = .valueAttached
        case .testCaseEnded:
          guard emitTestCaseEvents else {
            return nil
          }
          self = .testCaseEnded
        case .testCaseCancelled:
          guard emitTestCaseEvents else {
            return nil
          }
          self = .testCaseCancelled
        case .testEnded:
          self = .testEnded
        case .testSkipped:
          self = .testSkipped
        case .testCancelled:
          self = .testCancelled
        case .runEnded:
          self = .runEnded
        default:
          return nil
        }
      }
    }

    /// The kind of event.
    var kind: Kind

    /// The event's ID.
    ///
    /// - Warning: Event IDs are not yet part of the JSON schema.
    var _id: String?

    /// The instant at which the event occurred.
    public var instant: EncodedInstant<V>

    /// The issue that occurred, if any.
    ///
    /// The value of this property is `nil` unless the value of the
    /// ``kind-swift.property`` property is ``Kind-swift.enum/issueRecorded``.
    var issue: EncodedIssue<V>?

    /// The value that was attached, if any.
    ///
    /// The value of this property is `nil` unless the value of the
    /// ``kind-swift.property`` property is ``Kind-swift.enum/valueAttached``.
    ///
    /// To get an instance of ``Attachment`` from an instance of
    /// ``ABI/EncodedEvent`` of kind ``Kind-swift.enum/valueAttached``, pass the
    /// encoded event to ``Attachment/init(decoding:)-(ABI.EncodedEvent<V>)``.
    var attachment: EncodedAttachment<V>?

    /// Human-readable messages associated with this event that can be presented
    /// to the user.
    var messages: [EncodedMessage<V>]

    /// The ID of the test associated with this event, if any.
    var testID: EncodedTest<V>.ID?

    /// The ID of the test case associated with this event, if any.
    ///
    /// @Metadata {
    ///   @Available(Swift, introduced: 6.6)
    /// }
    var testCaseID: EncodedTestCase<V>.ID?

    /// The iteration of the `testID` being executed.
    ///
    /// This value is one-indexed; the first iteration is `1`.
    public var iteration: Int?

    /// The comments the test author provided for this event, if any.
    ///
    /// The value of this property contains the comments related to the primary
    /// user action that caused this event to be generated.
    ///
    /// Some kinds of events have additional associated comments. For example,
    /// when using ``withKnownIssue(_:isIntermittent:sourceLocation:_:)``, there
    /// can be separate comments for the "underlying" issue versus the known
    /// issue matcher, and either can be `nil`. In such cases, the secondary
    /// comment(s) are represented via a distinct property depending on the kind
    /// of that event.
    var comments: [String]?

    /// A source location associated with this event, if any.
    ///
    /// The value of this property represents the source location most closely
    /// related to the primary user action that caused this event to be
    /// generated.
    ///
    /// Some kinds of events have additional associated source locations. For
    /// example, when using ``withKnownIssue(_:isIntermittent:sourceLocation:_:)``,
    /// there can be separate source locations for the "underlying" issue versus
    /// the known issue matcher. In such cases, the secondary source location(s)
    /// are represented via a distinct property depending on the kind of that
    /// event.
    public var sourceLocation: EncodedSourceLocation<V>?

    init?(encoding event: borrowing Event, in eventContext: borrowing Event.Context, messages: borrowing [Event.HumanReadableOutputRecorder.Message] = []) {
      guard let encodedKind = Kind(encoding: event.kind, in: eventContext) else {
        return nil
      }
      kind = encodedKind

      switch event.kind {
      case let .issueRecorded(recordedIssue):
        issue = EncodedIssue(encoding: recordedIssue, in: eventContext)
      case let .valueAttached(attachment):
        self.attachment = EncodedAttachment(encoding: attachment)
      default:
        break
      }
      instant = EncodedInstant(encoding: event.instant)
      self.messages = messages.map(EncodedMessage.init)
      testID = event.testID.map(EncodedTest.ID.init)

      // Fields introduced in 6.4
      if V.versionNumber >= ABI.v6_4.versionNumber {
        iteration = eventContext.iteration
      }

      // Fields introduced in 6.5
      if V.versionNumber >= ABI.v6_5.versionNumber {
        switch event.kind {
        case let .issueRecorded(recordedIssue):
          comments = recordedIssue.comments.map(\.rawValue)
          sourceLocation = recordedIssue.sourceLocation.map { EncodedSourceLocation(encoding: $0) }
        case let .valueAttached(attachment):
          sourceLocation = EncodedSourceLocation<V>(encoding: attachment.sourceLocation)
        case let .testCaseCancelled(skipInfo),
          let .testSkipped(skipInfo),
          let .testCancelled(skipInfo):
          comments = Array(skipInfo.comment).map(\.rawValue)
          sourceLocation = skipInfo.sourceLocation.map { EncodedSourceLocation(encoding: $0) }
        default:
          break
        }
      }

      // Fields introduced in 6.6
      if V.versionNumber >= ABI.v6_6.versionNumber {
        testCaseID = event.testCaseID.map(EncodedTestCase<V>.ID.init)
      }

      // Experimental fields
      if V.includesExperimentalFields {
        if #available(_uint128API, *) {
          _id = String(describing: event.id)
        }
      }
    }
  }
}

// MARK: - Codable, JSON.Encodable

#if !SWT_NO_CODABLE
extension ABI.EncodedEvent: Codable {
  /// The keys used to encode ``ABI/EncodedEvent``.
  private enum _CodingKeys: String, CodingKey {
    case kind
    case instant
    case issue
    case attachment
    case messages
    case testID
    case testCaseID
    case iteration
    case comments
    case sourceLocation
  }

  public func encode(to encoder: any Encoder) throws(any Error) {
    try encoder.encodeJSONEncodableValue(self)
  }

  public init(from decoder: any Decoder) throws(any Error) {
    let container = try decoder.container(keyedBy: _CodingKeys.self)
    kind = try container.decode(Kind.self, forKey: .kind)
    instant = try container.decode(ABI.EncodedInstant<V>.self, forKey: .instant)
    issue = try container.decodeIfPresent(ABI.EncodedIssue<V>.self, forKey: .issue)
    attachment = try container.decodeIfPresent(ABI.EncodedAttachment<V>.self, forKey: .attachment)
    if V.alwaysDecodeMessagesField {
      messages = try container.decode([ABI.EncodedMessage<V>].self, forKey: .messages)
    } else {
      messages = try container.decodeIfPresent([ABI.EncodedMessage<V>].self, forKey: .messages) ?? []
    }
    testID = try container.decodeIfPresent(ABI.EncodedTest<V>.ID.self, forKey: .testID)
    testCaseID = try container.decodeIfPresent(ABI.EncodedTestCase<V>.ID.self, forKey: .testCaseID)
    iteration = try container.decodeIfPresent(Int.self, forKey: .iteration)
    comments = try container.decodeIfPresent([String].self, forKey: .comments)
    sourceLocation = try container.decodeIfPresent(ABI.EncodedSourceLocation<V>.self, forKey: .sourceLocation)
  }
}

extension ABI.EncodedEvent.Kind: Codable {
  public func encode(to encoder: any Encoder) throws(any Error) {
    try encoder.encodeJSONEncodableValue(self)
  }
}
#endif

extension ABI.EncodedEvent: JSON.Encodable {
  func jsonValue(in context: borrowing JSON.EncodingContext) throws(JSON.EncodingError) -> JSON.Value {
    var result = [String: JSON.Value]()

    result["kind"] = kind.rawValue.jsonValue(in: context)
    result["_id"] = _id?.jsonValue(in: context)
    result["instant"] = instant.jsonValue(in: context)
    result["issue"] = try issue?.jsonValue(in: context)
    result["attachment"] = attachment?.jsonValue(in: context)
    if V.alwaysEncodeMessagesField || !messages.isEmpty {
      result["messages"] = messages.jsonValue(in: context)
    }
    result["testID"] = testID?.stringValue.jsonValue(in: context)
    result["testCaseID"] = testCaseID?.stringValue.jsonValue(in: context)
    result["iteration"] = iteration?.jsonValue(in: context)
    result["comments"] = comments?.jsonValue(in: context)
    result["sourceLocation"] = sourceLocation?.jsonValue(in: context)

    return .object(result)
  }
}

extension ABI.EncodedEvent.Kind: JSON.Encodable {}

// MARK: - Conversion to/from library types

@_spi(ForToolsIntegrationOnly)
extension Event {
  /// Initialize an instance of this type from the given value.
  ///
  /// - Parameters:
  ///   - event: The encoded event to initialize this instance from.
  ///
  /// ``testID`` and ``testCaseID`` are always `nil` because we need information
  /// from the associated `ABI.EncodedTest` to properly decode those values.
  public init?<V>(decoding event: ABI.EncodedEvent<V>) {
    // SkipInfo will only be decoded for skip/cancel event kinds
    lazy var skipInfo = SkipInfo(decoding: event)

    let kind: Kind
    switch event.kind {
    case .runStarted:
      kind = .runStarted
    case .testStarted:
      kind = .testStarted
    case .testCaseStarted:
      kind = .testCaseStarted
    case .issueRecorded:
      guard let issue = Issue(decoding: event) else {
        return nil
      }
      kind = .issueRecorded(issue)
    case .valueAttached:
      guard let attachment = Attachment<AnyAttachable>(decoding: event) else {
        return nil
      }
      kind = .valueAttached(attachment)
    case .testCaseEnded:
      kind = .testCaseEnded
    case .testCaseCancelled:
      guard let skipInfo else {
        return nil
      }
      kind = .testCaseCancelled(skipInfo)
    case .testEnded:
      kind = .testEnded
    case .testSkipped:
      guard let skipInfo else {
        return nil
      }
      kind = .testSkipped(skipInfo)
    case .testCancelled:
      guard let skipInfo else {
        return nil
      }
      kind = .testCancelled(skipInfo)
    case .runEnded:
      kind = .runEnded
    }

    guard let instant = Test.Clock.Instant(decoding: event.instant) else { return nil }

    self.init(kind, testID: nil, testCaseID: nil, instant: instant)
    if #available(_uint128API, *),
       let id = event._id?.filter(\.isHexDigit),
       id.count == 32,
       let uint128Value = UInt128(id, radix: 16) {
      self._id = ID(uint128Value)
    }
  }

  /// Initialize an instance of this type from the given value.
  ///
  /// - Parameters:
  ///   - event: The encoded event to initialize this instance from.
  ///   - context: A context value that tracks decoded tests and events.
  public init?<V>(decoding event: ABI.EncodedEvent<V>, in context: inout ABI.Context) {
    self.init(decoding: event)

    if let encodedTestID = event.testID {
      guard let testID = context.test(identifiedBy: encodedTestID)?.id else {
        // Failed to find a corresponding test for the given test ID. The event
        // is malformed or was sent before the corresponding test record (which
        // should always be sent first).
        return nil
      }
      self.testID = testID

      if let encodedTestCaseID = event.testCaseID {
        guard let testCaseID = context.testCase(identifiedBy: encodedTestID, encodedTestCaseID)?.id else {
          // As above, but for the test case ID.
          return nil
        }
        self.testCaseID = testCaseID
      }
    }
  }
}

// MARK: - Automatic inclusion of messages

/// Whether or not to always include the `"messages"` field in encoded events
/// even when it is an empty array.
#if DEBUG
private var _alwaysIncludeMessagesField: Bool? {
  Environment.flag(named: "SWIFT_TESTING_EVENT_STREAM_MESSAGES_FIELD_ENABLED")
}
#else
private let _alwaysIncludeMessagesField = Environment.flag(named: "SWIFT_TESTING_EVENT_STREAM_MESSAGES_FIELD_ENABLED")
#endif

extension ABI.Version {
  /// Whether or not to always include the `"messages"` field when encoding
  /// events even when it is an empty array.
  static var alwaysEncodeMessagesField: Bool {
    // If the environment variable above is set to `true`, then even newer
    // schema versions should encode the "messages" field.

    _alwaysIncludeMessagesField == true || versionNumber < ABI.v6_5.versionNumber
  }

  /// Whether or not to require the presence of the `"messages"` field in
  /// _decoded_ events.
  static var alwaysDecodeMessagesField: Bool {
    // Whether or not the field is required during decoding is solely dependent
    // on the schema version, not on the environment variable.

    versionNumber < ABI.v6_5.versionNumber
  }
}
#endif
