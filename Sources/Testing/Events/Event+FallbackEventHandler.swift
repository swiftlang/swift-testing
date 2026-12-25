//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2025 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

private import _TestingInternals

#if !SWT_NO_INTEROP
#if SWT_NO_ABI_JSON_SCHEMA
#error("Platform-specific misconfiguration: support for the fallback event handler (XCTest interop) requires support for the ABI JSON schema")
#endif
#if SWT_NO_CODABLE
#error("Platform-specific misconfiguration: support for the fallback event handler (XCTest interop) requires support for 'Codable'")
#endif
#endif

@_spi(Experimental) @_spi(ForToolsIntegrationOnly)
public enum Interop: Sendable {}

@diagnose(StrictMemorySafety, as: ignored)
extension Interop {
  public enum Mode: String, Sendable, CaseIterable {
    /// The interop feature is not active.
    case none

    /// Show runtime warnings for assertion failures caused by primitives
    /// from other test libraries. The overall test case success/failure is
    /// therefore not affected.
    ///
    /// Show runtime warning issues for XCTest API usage when running a
    /// Swift Testing test.
    case limited

    /// Show assertion failures caused by primitives from other test
    /// libraries.
    ///
    /// Show runtime warning issues for XCTest API usage when running a
    /// Swift Testing test.
    case complete

    /// Show assertion failures caused by primitives from other test
    /// libraries.
    ///
    /// `fatalError` upon any XCTest assertion failures when running a
    /// Swift Testing test.
    case strict
  }
}

extension Interop.Mode {
  /// The name for the environment variable which if set, overrides the default
  /// interop mode.
  static let interopModeEnvKey = "SWIFT_TESTING_XCTEST_INTEROP_MODE"

  /// Whether this interop mode causes Swift Testing to install a fallback event
  /// handler ahead of running tests.
  var requiresInstallation: Bool {
    self != .none
  }

  /// Current interop mode, which should not be changed after tests start
  /// running.
  @_spi(Experimental) @_spi(ForToolsIntegrationOnly)
  public static let current: Self = {
    Environment.variable(named: interopModeEnvKey).flatMap(Interop.Mode.init) ?? .limited
  }()
}

@diagnose(StrictMemorySafety, as: ignored)
extension Event {
  /// Attempt to handle an event encoded as JSON as if it had been generated in
  /// the current testing context.
  ///
  /// If the event contains an issue, handle it, but also record a warning issue
  /// notifying the user that interop was performed.
  ///
  /// - Parameters:
  ///   - recordJSON: The JSON encoding of an event record.
  ///   - version: The ABI version to use for decoding `recordJSON`.
  ///
  /// - Throws: Any error that prevented handling the encoded record.
  ///
  /// - Important: This function only handles a subset of event kinds.
  static func handle<V>(_ recordJSON: Span<UInt8>, encodedWith version: V.Type) throws where V: ABI.Version {
#if !SWT_NO_INTEROP
    let record = try JSON.decode(ABI.Record<V>.self, from: recordJSON)
    guard case .event(let event) = record.kind,
          var issue = Issue(decoding: event) else {
      return
    }

    let xctestWarningMessage =
      "Replace XCTest API such as 'XCTAssert' with a Swift Testing equivalent such as '#expect'."

    // For the time being, assume that cross-library issues originate from XCTest
    lazy var warnForXCTestUsageIssue =
      Issue(
        kind: .apiMisused, severity: .warning,
        comments: [
          .init(rawValue: xctestWarningMessage)
        ], sourceContext: issue.sourceContext)

    // Unconditionally downgrade interop issues to warning for limited interop mode.
    // Otherwise, preserve the issue severity.
    switch Interop.Mode.current {
    case .none: return  // In practice, this branch should be unreachable since we don't install our handler for mode == .none
    case .limited:
      issue.severity = .warning
      issue.record()
      warnForXCTestUsageIssue.record()
    case .complete:
      issue.record()
      warnForXCTestUsageIssue.record()
    case .strict:
      issue.record()
      fatalError(
        "\(xctestWarningMessage) This is a fatal error because strict interop mode is active (\(Interop.Mode.interopModeEnvKey)=strict)",
      )
    }
#endif
  }

  /// Get the best available source location to use when diagnosing an issue
  /// decoding a bad record JSON blob.
  ///
  /// - Parameters:
  ///   - recordJSON: The undecodable JSON.
  ///
  /// - Returns: A source location to use when reporting an issue about
  ///   `recordJSON`.
  private static func _bestAvailableSourceLocation(forInvalidRecordJSON recordJSON: Span<UInt8>) -> SourceLocation {
    // TODO: try to actually extract a source location from arbitrary JSON?

    // If there's a test associated with the current task, it should have a
    // source location associated with it.
    if let test = Test.current {
      return test.sourceLocation
    }

    return .unknown
  }

#if !SWT_NO_INTEROP
  /// The fallback event handler to install when Swift Testing is the active
  /// testing library.
  private static let _ourFallbackEventHandler: SWTFallbackEventHandler = {
    recordJSONSchemaVersionNumber, recordJSONBaseAddress, recordJSONByteCount, _ in
    let version =
      String(validatingCString: recordJSONSchemaVersionNumber)
      .flatMap(VersionNumber.init)
      .flatMap { ABI.version(forVersionNumber: $0) } ?? ABI.v0.self
    let recordJSON = unsafe Span<UInt8>(_unsafeStart: recordJSONBaseAddress, count: recordJSONByteCount)
    do {
      try Self.handle(recordJSON, encodedWith: version)
    } catch {
      // Surface otherwise "unhandleable" records instead of dropping them silently
      let errorContext: Comment = """
        Another test library reported a test event that Swift Testing could not decode. Inspect the payload to determine if this was a test assertion failure.

        Error:
        \(error)

        Raw payload:
        \(ContiguousArray(recordJSON))
        """

      // Try to figure out a reasonable source context for this issue.
      let sourceContext = SourceContext(
        backtrace: .current(),
        sourceLocation: _bestAvailableSourceLocation(forInvalidRecordJSON: recordJSON)
      )

      // Record the issue.
      Issue(
        kind: .system,
        comments: [errorContext],
        sourceContext: sourceContext
      ).record()
    }
  }
#endif

  /// The implementation of ``installFallbackEventHandler()``.
  private static let _installFallbackEventHandler: Bool = {
    #if !SWT_NO_INTEROP
    if Interop.Mode.current.requiresInstallation {
      return _swift_testing_installFallbackEventHandler(unsafe Self._ourFallbackEventHandler)
    }
    #endif
    return false
  }()

  /// Installs the Swift Testing's fallback event handler, indicating that it is
  /// the active testing library. You can only try installing the handler once,
  /// so extra attempts will return the status from the first attempt.
  ///
  /// The handler receives events created by other testing libraries and tries
  /// to emulate behaviour in Swift Testing where possible. For example, an
  /// `XCTAssert` failure reported by the XCTest API can be recorded as an
  /// `Issue` in Swift Testing.
  ///
  /// - Returns: Whether the installation succeeded. The installation typically
  ///   fails because the _TestingInterop library was not available at runtime or
  ///   another testing library has already installed a fallback event handler.
  static func installFallbackEventHandler() -> Bool {
    _installFallbackEventHandler
  }

  /// Post this event to the currently-installed fallback event handler.
  ///
  /// - Parameters:
  ///   - context: The context associated with this event.
  ///
  /// - Returns: Whether or not the fallback event handler was invoked. If the
  ///   currently-installed handler belongs to the testing library, returns
  ///   `false`.
  borrowing func postToFallbackEventHandler(in context: borrowing Context) -> Bool {
#if !SWT_NO_INTEROP
    return Self._postToFallbackEventHandler?(self, context) != nil
#else
    return false
#endif
  }

#if !SWT_NO_INTEROP
  /// The implementation of ``postToFallbackEventHandler(in:)`` that actually
  /// invokes the installed fallback event handler.
  ///
  /// If there was no fallback event handler installed, or if the installed
  /// handler belongs to the testing library (and so shouldn't be called by us),
  /// the value of this property is `nil`.
  private static let _postToFallbackEventHandler: Event.Handler? = {
    // If Swift Testing API is called when mode == none, XCTest might still have
    // installed a fallback event handler. We should refuse to send any events.
    guard
      Interop.Mode.current != .none,
      let fallbackEventHandler = _swift_testing_getFallbackEventHandler()
    else {
      return nil
    }

    let fallbackEventHandlerAddress = unsafe castCFunction(fallbackEventHandler, to: UnsafeRawPointer.self)
    let ourFallbackEventHandlerAddress = unsafe castCFunction(
      Self._ourFallbackEventHandler, to: UnsafeRawPointer.self)
    if unsafe fallbackEventHandlerAddress == ourFallbackEventHandlerAddress {
      // The fallback event handler belongs to Swift Testing, so we don't want
      // to call it on our own behalf.
      return nil
    }

    // Encode the event as JSON and pass it to the handler.
    let abiVersion = ABI.v6_3.self
    return abiVersion.encodingEventHandler(encodeAsJSONLines: false) { recordJSON in
      recordJSON.withUnsafeBufferPointer { recordJSON in
        if let recordJSONBaseAddress = recordJSON.baseAddress {
          unsafe fallbackEventHandler(
            String(describing: abiVersion.versionNumber),
            recordJSONBaseAddress,
            recordJSON.count,
            nil
          )
        }
      }
    }
  }()
#endif
}

#if !SWT_NO_CODABLE
// MARK: - Codable

extension Interop.Mode: Codable {}
#endif
