//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

private import _TestingInternals

#if !SWT_NO_FILE_CLONING
private import _TestingInternals.StubsOnly
#endif

/// A type describing values that can be attached to the output of a test run
/// and inspected later by the user.
///
/// To create an attachment, you need a value of some type that conforms to
/// ``Attachable``. Initialize an instance of ``Attachment`` with that value
/// and, optionally, a preferred filename to use when saving the attachment. To
/// record the attachment, call ``Attachment/record(_:sourceLocation:)``.
/// Alternatively, pass your attachable value directly to ``Attachment/record(_:named:sourceLocation:)``.
///
/// @Metadata {
///   @Available(Swift, introduced: 6.2)
///   @Available(Xcode, introduced: 26.0)
/// }
public struct Attachment<AttachableValue> where AttachableValue: Attachable & ~Copyable {
  /// Storage for ``attachableValue-7dyjv``.
  private var _storage: Allocated<AttachableValue>

  /// The path to which the this attachment was saved, if any.
  ///
  /// If a developer sets the ``Configuration/attachmentsPath`` property of the
  /// current configuration before running tests, or if a developer passes
  /// `--attachments-path` on the command line, then attachments will be
  /// automatically saved when they are attached and the value of this property
  /// will describe the paths where they were saved. A developer can use the
  /// ``AttachmentSavingTrait`` trait type to defer or skip saving attachments.
  ///
  /// If no destination path is set, or if an error occurred while saving this
  /// attachment, the value of this property is `nil`.
  @_spi(ForToolsIntegrationOnly)
  public var fileSystemPath: String?

  /// The default preferred name to use if the developer does not supply one.
  package static var defaultPreferredName: String {
    "untitled"
  }

  /// Storage for ``preferredName``.
  fileprivate var _preferredName: String?

  /// A filename to use when saving this attachment.
  ///
  /// The value of this property is used as a hint to the testing library. The
  /// testing library may substitute a different filename as needed. If the
  /// value of this property has not been explicitly set, the testing library
  /// will attempt to generate its own value.
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.2)
  ///   @Available(Xcode, introduced: 26.0)
  /// }
  public var preferredName: String {
    let suggestedName = if let _preferredName, !_preferredName.isEmpty {
      _preferredName
    } else {
      Self.defaultPreferredName
    }
    return attachableValue.preferredName(for: self, basedOn: suggestedName)
  }

  /// The source location of this instance.
  ///
  /// This property is not part of the public interface of the testing library.
  /// It is initially set when the attachment is created and is updated later
  /// when the attachment is attached to something.
  ///
  /// The value of this property is used when recording issues associated with
  /// the attachment.
  @_spi(ForToolsIntegrationOnly)
  public internal(set) var sourceLocation: SourceLocation
}

extension Attachment: Sendable where AttachableValue: Sendable & ~Copyable {}

// MARK: - Initializing an attachment

extension Attachment where AttachableValue: ~Copyable {
  /// Initialize an instance of this type that encloses the given attachable
  /// value.
  ///
  /// - Parameters:
  ///   - attachableValue: The value that will be attached to the output of the
  ///     test run.
  ///   - preferredName: The preferred name of the attachment to use when saving
  ///     it. If `nil`, the testing library attempts to generate a reasonable
  ///     filename for the attached value.
  ///   - sourceLocation: The source location of the call to this initializer.
  ///     This value is used when recording issues associated with the
  ///     attachment.
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.2)
  ///   @Available(Xcode, introduced: 26.0)
  /// }
  public init(_ attachableValue: consuming AttachableValue, named preferredName: String? = nil, sourceLocation: SourceLocation = #Testing::sourceLocation) {
    self._storage = Allocated(attachableValue)
    self._preferredName = preferredName
    self.sourceLocation = sourceLocation
  }
}

/// A type-erased wrapper type that represents any attachable value.
///
/// This type is not generally visible to developers. It is used when posting
/// events of kind ``Event/Kind/valueAttached(_:)``. Test tools authors who use
/// `@_spi(ForToolsIntegrationOnly)` will see instances of this type when
/// handling those events.
///
/// @Comment {
///   Swift's type system requires that this type be at least as visible as
///   `Event.Kind.valueAttached(_:)`, otherwise it would be declared private.
/// }
@_spi(ForToolsIntegrationOnly)
public struct AnyAttachable: AttachableWrapper, Sendable, Copyable {
  public struct Wrapped: Sendable {}

  public var wrappedValue: Wrapped {
    Wrapped()
  }

  init<A>(_ attachment: Attachment<A>) where A: Attachable & Sendable & ~Copyable {
    _estimatedAttachmentByteCount = { attachment.attachableValue.estimatedAttachmentByteCount }
    _withUnsafeBytes = {
      @diagnose(DeprecatedDeclaration, as: ignored)
      let _ = try attachment.withUnsafeBytes($0)
    }
    if #available(_spanAPI, *) {
      // The compiler cannot see that the lifetime of `attachment.span` is bound
      // to that of `self`, so we must use `_overrideLifetime()` to show it.
      _span = { unsafe try _overrideLifetime(attachment.span, borrowing: ()) } as _Span
    }
    _preferredName = { attachment.attachableValue.preferredName(for: attachment, basedOn: $0) }
#if !SWT_NO_FILE_CLONING
    _clone = { attachment.attachableValue.clone(toFileAtPath: $0, for: attachment) }
#endif
  }

  /// The implementation of ``estimatedAttachmentByteCount`` borrowed from the
  /// original attachment.
  private var _estimatedAttachmentByteCount: @Sendable () -> Int?

  public var estimatedAttachmentByteCount: Int? {
    _estimatedAttachmentByteCount()
  }

  /// The implementation of ``withUnsafeBytes(for:_:)`` borrowed from the
  /// original attachment.
  private var _withUnsafeBytes: @Sendable ((UnsafeRawBufferPointer) throws(any Error) -> Void) throws(any Error) -> Void

  public func withUnsafeBytes<R>(for attachment: borrowing Attachment<Self>, _ body: (UnsafeRawBufferPointer) throws(any Error) -> R) throws(any Error) -> R {
    var result: R!
    try _withUnsafeBytes { bytes in
      result = try body(bytes)
    }
    return result
  }

  /// The type of the `_span` property, which provides the implementation of
  /// ``span(for:)``.
  ///
  /// Because stored properties cannot have availability annotations, `_span`
  /// is stored as an existential. We use this type to recover its value.
  @available(_spanAPI, *)
  private typealias _Span = @_lifetime(immortal) @Sendable () throws(any Error) -> AttachableSpan

  /// The implementation of ``span(for:)`` borrowed from the original
  /// attachment.
  ///
  /// Because stored properties cannot have availability annotations, this
  /// closure is stored as an existential.
  private var _span: (any Sendable)?

  @available(_spanAPI, *)
  @_lifetime(borrow self)
  public borrowing func span(for attachment: borrowing Attachment<Self>) throws(any Error) -> AttachableSpan {
    let span = _span as! _Span
    return try span()
  }

  /// The implementation of ``preferredName(for:basedOn:)`` borrowed from the
  /// original attachment.
  private var _preferredName: @Sendable (String) -> String

  public borrowing func preferredName(for attachment: borrowing Attachment<Self>, basedOn suggestedName: String) -> String {
    _preferredName(suggestedName)
  }

#if !SWT_NO_FILE_CLONING
  /// The implementation of ``clone(toFileAtPath:)`` borrowed from the original
  /// attachment.
  private var _clone: @Sendable (String) -> Bool

  package func clone(toFileAtPath filePath: String) -> Bool {
    _clone(filePath)
  }
#endif
}

extension Attachment<AnyAttachable> {
  init(_ attachment: Attachment<some Attachable & Sendable & ~Copyable>) {
    self.init(
      AnyAttachable(copy attachment),
      named: attachment._preferredName,
      sourceLocation: attachment.sourceLocation
    )
    fileSystemPath = attachment.fileSystemPath
  }
}

#if !SWT_NO_FILE_CLONING
extension AnyAttachable: FileClonable {}
#endif

// MARK: - Describing an attachment

#if os(anyAppleOS)
@_preInverseGenerics
#endif
extension Attachment: CustomStringConvertible where AttachableValue: ~Copyable {
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.2)
  ///   @Available(Xcode, introduced: 26.0)
  /// }
  public var description: String {
#if !hasFeature(Embedded)
    if #available(_castingWithNonCopyableGenerics, *), let attachableValue = makeExistential(attachableValue) {
      return #""\#(preferredName)": \#(String(describingForTest: attachableValue))"#
    }
    let typeInfo = TypeInfo(describing: AttachableValue.self)
    return #""\#(preferredName)": instance of '\#(typeInfo.unqualifiedName)'"#
#else
    return #""\#(preferredName)""#
#endif
  }
}

// MARK: - Getting an attachable value from an attachment

extension Attachment where AttachableValue: ~Copyable {
  /// The value of this attachment.
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.2)
  ///   @Available(Xcode, introduced: 26.0)
  /// }
  @_disfavoredOverload public var attachableValue: AttachableValue {
    _read {
      yield _storage.value
    }
  }
}

extension Attachment where AttachableValue: AttachableWrapper & ~Copyable {
  /// The value of this attachment.
  ///
  /// When the attachable value's type conforms to ``AttachableWrapper``, the
  /// value of this property equals the wrapper's underlying attachable value.
  /// To access the attachable value as an instance of `T` (where `T` conforms
  /// to ``AttachableWrapper``), specify the type explicitly:
  ///
  /// ```swift
  /// let attachableValue = attachment.attachableValue as T
  /// ```
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.2)
  ///   @Available(Xcode, introduced: 26.0)
  /// }
  public var attachableValue: AttachableValue.Wrapped {
    _read {
      yield attachableValue.wrappedValue
    }
  }
}

// MARK: - Attaching an attachment to a test (etc.)

extension Attachment where AttachableValue: Sendable & ~Copyable {
  /// Attach an attachment to the current test.
  ///
  /// - Parameters:
  ///   - attachment: The attachment to attach.
  ///   - sourceLocation: The source location of the call to this function.
  ///
  /// When `attachableValue` is an instance of a type that does not conform to
  /// the [`Sendable`](https://developer.apple.com/documentation/swift/sendable)
  /// protocol, the testing library calls its ``Attachable/withUnsafeBytes(for:_:)``
  /// immediately and records a copy of the resulting buffer instead. If
  /// `attachableValue` throws an error when the testing library calls its
  /// ``Attachable/withUnsafeBytes(for:_:)`` function, the testing library
  /// records that error as an issue in the current test.
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.2)
  ///   @Available(Xcode, introduced: 26.0)
  /// }
  @_documentation(visibility: private)
  public static func record(_ attachment: consuming Self, sourceLocation: SourceLocation = #Testing::sourceLocation) {
    let attachmentCopy = Attachment<AnyAttachable>(attachment)
    Event.post(.valueAttached(attachmentCopy))
  }

  /// Attach a value to the current test.
  ///
  /// - Parameters:
  ///   - attachableValue: The value to attach.
  ///   - preferredName: The preferred name of the attachment to use when saving
  ///     it. If `nil`, the testing library attempts to generate a reasonable
  ///     filename for the attached value.
  ///   - sourceLocation: The source location of the call to this function.
  ///
  /// When `attachableValue` is an instance of a type that does not conform to
  /// the [`Sendable`](https://developer.apple.com/documentation/swift/sendable)
  /// protocol, the testing library calls its ``Attachable/withUnsafeBytes(for:_:)``
  /// immediately and records a copy of the resulting buffer instead. If
  /// `attachableValue` throws an error when the testing library calls its
  /// ``Attachable/withUnsafeBytes(for:_:)`` function, the testing library
  /// records that error as an issue in the current test.
  ///
  /// This function creates a new instance of ``Attachment`` and immediately
  /// attaches it to the current test.
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.2)
  ///   @Available(Xcode, introduced: 26.0)
  /// }
  @_documentation(visibility: private)
  public static func record(_ attachableValue: consuming AttachableValue, named preferredName: String? = nil, sourceLocation: SourceLocation = #Testing::sourceLocation) {
    record(Self(attachableValue, named: preferredName, sourceLocation: sourceLocation), sourceLocation: sourceLocation)
  }
}

extension Attachment where AttachableValue: ~Copyable {
  /// Attach an attachment to the current test.
  ///
  /// - Parameters:
  ///   - attachment: The attachment to attach.
  ///   - sourceLocation: The source location of the call to this function.
  ///
  /// When `attachableValue` is an instance of a type that does not conform to
  /// the [`Sendable`](https://developer.apple.com/documentation/swift/sendable)
  /// protocol, the testing library calls its ``Attachable/withUnsafeBytes(for:_:)``
  /// immediately and records a copy of the resulting buffer instead. If
  /// `attachableValue` throws an error when the testing library calls its
  /// ``Attachable/withUnsafeBytes(for:_:)`` function, the testing library
  /// records that error as an issue in the current test.
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.2)
  ///   @Available(Xcode, introduced: 26.0)
  /// }
  public static func record(_ attachment: consuming Self, sourceLocation: SourceLocation = #Testing::sourceLocation) {
    do {
      var bufferCopy = ContiguousArray<UInt8>()
      if attachment.useAttachmentSpanIfAvailable, #available(_spanAPI, *) {
        let span = try attachment.span
        bufferCopy = span.withUnsafeBytes { ContiguousArray($0) }
      } else {
        @diagnose(DeprecatedDeclaration, as: ignored)
        let _ = try attachment.withUnsafeBytes { bufferCopy = ContiguousArray($0) }
      }
      Attachment<ContiguousArray>.record(bufferCopy, sourceLocation: sourceLocation)
    } catch {
      let sourceContext = SourceContext(backtrace: .current(), sourceLocation: sourceLocation)
      Issue(kind: .valueAttachmentFailed(error), severity: .warning, comments: [], sourceContext: sourceContext).record()
    }
  }

  /// Attach a value to the current test.
  ///
  /// - Parameters:
  ///   - attachableValue: The value to attach.
  ///   - preferredName: The preferred name of the attachment to use when saving
  ///     it. If `nil`, the testing library attempts to generate a reasonable
  ///     filename for the attached value.
  ///   - sourceLocation: The source location of the call to this function.
  ///
  /// When `attachableValue` is an instance of a type that does not conform to
  /// the [`Sendable`](https://developer.apple.com/documentation/swift/sendable)
  /// protocol, the testing library calls its ``Attachable/withUnsafeBytes(for:_:)``
  /// immediately and records a copy of the resulting buffer instead. If
  /// `attachableValue` throws an error when the testing library calls its
  /// ``Attachable/withUnsafeBytes(for:_:)`` function, the testing library
  /// records that error as an issue in the current test.
  ///
  /// This function creates a new instance of ``Attachment`` and immediately
  /// attaches it to the current test.
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.2)
  ///   @Available(Xcode, introduced: 26.0)
  /// }
  public static func record(_ attachableValue: consuming AttachableValue, named preferredName: String? = nil, sourceLocation: SourceLocation = #Testing::sourceLocation) {
    record(Self(attachableValue, named: preferredName, sourceLocation: sourceLocation), sourceLocation: sourceLocation)
  }
}

// MARK: - Getting the serialized form of an attachable value (generically)

extension Attachment where AttachableValue: ~Copyable {
  /// Call a function and pass a buffer representing the value of this
  /// instance's ``attachableValue-2tnj5`` property to it.
  ///
  /// - Parameters:
  ///   - body: A function to call. A temporary buffer containing a data
  ///     representation of this instance is passed to it.
  ///
  /// - Returns: Whatever is returned by `body`.
  ///
  /// - Throws: Whatever is thrown by `body`, or any error that prevented the
  ///   creation of the buffer.
  ///
  /// The testing library uses this function when saving an attachment. This
  /// function calls the ``Attachable/withUnsafeBytes(for:_:)`` function on this
  /// attachment's ``attachableValue-2tnj5`` property.
  ///
  /// @Metadata {
  ///   @Available(Swift, introduced: 6.2)
  ///   @Available(Xcode, introduced: 26.0)
  /// }
  @available(swift, deprecated: 100000.0, message: "Call 'span' instead of 'withUnsafeBytes(_:)'.")
  @inlinable public borrowing func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws(any Error) -> R) throws(any Error) -> R {
    try attachableValue.withUnsafeBytes(for: self, body)
  }

  /// A span representing the value of this instance's ``attachableValue-2tnj5``
  /// property.
  ///
  /// - Throws: Any error that prevented the creation of the span.
  ///
  /// The testing library uses this property when saving an attachment. This
  /// property calls the ``Attachable/span(for:)`` function on this
  /// attachment's ``attachableValue-2tnj5`` property.
  @available(_spanAPI, *)
  public var span: AttachableSpan {
    @_lifetime(borrow self)
    borrowing get throws(AttachableValue.AttachableSpanFailure) {
#if compiler(>=6.5)
      try _storage.value.span(for: self)
#else
      // The compiler cannot see that the lifetime of `attachableValue` is equal
      // to that of `self`, so we must use `_overrideLifetime()` to show it.
      @_lifetime(borrow owner)
      func open(_ attachableValue: borrowing AttachableValue, _ owner: borrowing Self) throws(AttachableValue.AttachableSpanFailure) -> AttachableSpan {
        unsafe try _overrideLifetime(attachableValue.span(for: owner), borrowing: owner)
      }
      return try open(attachableValue, self)
#endif
    }
  }

  /// Whether or not the testing library should use ``span`` when available, or
  /// always use ``withUnsafeBytes(_:)`` instead.
  ///
  /// Currently, the testing library always prefers ``withUnsafeBytes(_:)`` over
  /// ``span`` because third-party ``Attachable`` types may not have implemented
  /// the latter yet and the default implementation must impose a copy.
  var useAttachmentSpanIfAvailable: Bool {
    _useAttachmentSpanIfAvailable
  }
}

/// Storage for ``Attachment/useAttachmentSpanIfAvailable``.
private let _useAttachmentSpanIfAvailable: Bool = {
  guard #available(_spanAPI, *) else {
    return false
  }
#if DEBUG
  // Enable `span` in debug builds to ensure we have code coverage.
  return true
#elseif SWT_USE_ATTACHMENT_SPAN_WHEN_AVAILABLE
  return Environment.variable(named: "SWT_USE_ATTACHMENT_SPAN_WHEN_AVAILABLE") ?? false
#else
  return false
#endif
}()

#if !SWT_NO_FILE_IO
// MARK: - Writing

extension Attachable where Self: ~Copyable {
#if !SWT_NO_FILE_CLONING
  /// Clone the file this instance represents to the given file path if it
  /// conforms to ``FileClonable``.
  ///
  /// - Parameters:
  ///   - filePath: The path to clone this instance to.
  ///
  /// - Returns: Whether or not the file was successfully cloned.
  ///
  /// See ``FileClonable`` for more information.
  fileprivate func clone(toFileAtPath filePath: String, for attachment: borrowing Attachment<Self>) -> Bool {
    if #available(_castingWithNonCopyableGenerics, *),
       let self = makeExistential(self) as? any FileClonable {
      return self.clone(toFileAtPath: filePath)
    }
    return false
  }
#endif

  /// Write this instance to the given file system path.
  ///
  /// - Parameters:
  ///   - filePath: The path to write to.
  ///   - attachment: The attachment that is requesting this instance be written
  ///     (that is, the attachment containing this instance.)
  ///
  /// - Throws: Any error that prevented writing this instance to `filePath`.
  ///
  /// The testing library uses this function when saving an attachment. If there
  /// is already a file at `filePath`, the implementation throws an instance of
  /// ``CError`` with code `EEXIST`.
  borrowing func write(toFileAtPath filePath: String, for attachment: borrowing Attachment<Self>) throws(any Error) {
#if !SWT_NO_FILE_CLONING
    if clone(toFileAtPath: filePath, for: attachment) {
      return
    }
#endif

    // The underlying `fopen()` call should fail with `EEXIST` if a file
    // exists at `filePath`.
    let file = try FileHandle(atPath: filePath, options: [.writeAccess, .creationRequired])

    if attachment.useAttachmentSpanIfAvailable, #available(_spanAPI, *) {
      let span = try attachment.span
      try file.write(span.span)
    } else {
      @diagnose(DeprecatedDeclaration, as: ignored)
      let _ = try withUnsafeBytes(for: attachment) { buffer in
        try file.write(buffer.bytes)
      }
    }
  }
}

extension Attachment where AttachableValue: ~Copyable {
  /// Write the attachment's contents to a file in the specified directory.
  ///
  /// - Parameters:
  ///   - directoryPath: The directory that should contain the attachment when
  ///     written.
  ///
  /// - Throws: Any error preventing writing the attachment.
  ///
  /// - Returns: The path to the file that was written.
  ///
  /// The attachment is written to a file _within_ `directoryPath`, whose name
  /// is derived from the value of the ``Attachment/preferredName`` property.
  ///
  /// If you pass `--attachments-path` to `swift test`, the testing library
  /// automatically uses this function to save attachments to the directory you
  /// specify.
  ///
  /// This function does not get or set the value of the attachment's
  /// ``fileSystemPath`` property. The caller is responsible for setting the
  /// value of this property if needed.
  ///
  /// This function is provided as a convenience to allow tools authors to save
  /// attachments the same way that Swift Package Manager does. You are not
  /// required to use this function.
  @_spi(ForToolsIntegrationOnly)
  public borrowing func write(toFileInDirectoryAtPath directoryPath: String) throws(any Error) -> String {
    try write(
      toFileInDirectoryAtPath: directoryPath,
      appending: String(UInt64.random(in: 0 ..< .max), radix: 36)
    )
  }

  /// Write the attachment's contents to a file at the specified path.
  ///
  /// - Parameters:
  ///   - filePath: The path to which the attachment should be written.
  ///
  /// - Throws: Any error preventing writing the attachment.
  ///
  /// The testing library uses this function when saving an attachment. If there
  /// is already a file at `filePath`, the implementation throws an error in the
  /// POSIX domain with code `EEXIST`. For technical reasons, this error is not
  /// an instance of Foundation's [`POSIXError`](https://developer.apple.com/documentation/foundation/posixerror)
  /// type.
  ///
  /// This function does not get or set the value of the attachment's
  /// ``fileSystemPath`` property. The caller is responsible for setting the
  /// value of this property if needed.
  ///
  /// This function is provided as a convenience to allow tools authors to save
  /// attachments the same way that Swift Package Manager does. You are not
  /// required to use this function.
  @_spi(ForToolsIntegrationOnly)
  public borrowing func write(toFileAtPath filePath: String) throws(any Error) {
    try attachableValue.write(toFileAtPath: filePath, for: self)
  }

  /// Write the attachment's contents to a file in the specified directory.
  ///
  /// - Parameters:
  ///   - directoryPath: The directory to which the attachment should be
  ///     written.
  ///   - usingPreferredName: Whether or not to use the attachment's preferred
  ///     name. If `false`, ``defaultPreferredName`` is used instead.
  ///   - suffix: A suffix to attach to the file name (instead of randomly
  ///     generating one.) This value may be evaluated multiple times.
  ///
  /// - Throws: Any error preventing writing the attachment.
  ///
  /// - Returns: The path to the file that was written.
  ///
  /// The attachment is written to a file _within_ `directoryPath`, whose name
  /// is derived from the value of the ``Attachment/preferredName`` property and
  /// the value of `suffix`.
  ///
  /// If the argument `suffix` always produces the same string, the result of
  /// this function is undefined.
  borrowing func write(toFileInDirectoryAtPath directoryPath: String, usingPreferredName: Bool = true, appending suffix: @autoclosure () -> String) throws(any Error) -> String {
    let result: String

    let preferredName = usingPreferredName ? preferredName : Self.defaultPreferredName

    do {
      // First, attempt to create the file with the exact preferred name. If a
      // file exists at this path, an error with code `EEXIST` will be thrown
      // and we'll try again by adding a suffix.
      let preferredPath = appendPathComponent(preferredName, to: directoryPath)
      try attachableValue.write(toFileAtPath: preferredPath, for: self)
      result = preferredPath
    } catch {
      // Split the extension(s) off the preferred name. The first component in
      // the resulting array is our base name.
      var preferredNameComponents = preferredName.split(separator: ".", omittingEmptySubsequences: false)
      let firstPreferredNameComponent = preferredNameComponents[0]

      while true {
        preferredNameComponents[0] = "\(firstPreferredNameComponent)-\(suffix())"
        let preferredName = preferredNameComponents.joined(separator: ".")
        let preferredPath = appendPathComponent(preferredName, to: directoryPath)

        func isEEXIST(_ error: any Error) -> Bool {
          error._code == swt_EEXIST() && error._domain == "NSPOSIXErrorDomain"
        }

        // Propagate any error *except* EEXIST, which would indicate that the
        // name was already in use (so we should try again with a new suffix.)
        do {
          try write(toFileAtPath: preferredPath)
          result = preferredPath
          break
        } catch where isEEXIST(error) {
          // Try again with a new suffix.
          continue
        } catch where usingPreferredName {
          // Try again with the default name before giving up.
          return try write(toFileInDirectoryAtPath: directoryPath, usingPreferredName: false, appending: suffix())
        }
      }
    }

    return result
  }
}

extension Runner {
  /// Modify this runner's configured event handler so that it handles "value
  /// attached" events and saves attachments where necessary.
  mutating func configureAttachmentHandling() {
    configuration.eventHandler = { [oldEventHandler = configuration.eventHandler] event, context in
      var event = copy event
      if case .valueAttached = event.kind {
        guard let configuration = context.configuration,
              configuration.handleValueAttachedEvent(&event, in: context) else {
          // The attachment could not be handled, so suppress this event.
          return
        }
      }
      oldEventHandler(event, context)
    }
  }
}

extension Configuration {
  /// Handle the given "value attached" event.
  ///
  /// - Parameters:
  ///   - event: The event to handle. This event must be of kind
  ///     ``Event/Kind/valueAttached(_:)``. If the associated attachment's
  ///     ``Attachment/fileSystemPath`` property is not `nil`, this function
  ///     does nothing.
  ///   - context: The context associated with the event.
  ///
  /// - Returns: Whether or not to continue handling the event.
  ///
  /// This function is called automatically by ``handleEvent(_:in:)``. You do
  /// not need to call it elsewhere. It automatically saves the attachment
  /// associated with `event` and modifies `event` to include the path where the
  /// attachment was saved.
  fileprivate func handleValueAttachedEvent(_ event: inout Event, in eventContext: borrowing Event.Context) -> Bool {
    guard let attachmentsPath else {
      // If there is no path to which attachments should be written, there's
      // nothing to do here. The event handler may still want to handle it.
      return true
    }

    guard case let .valueAttached(attachment) = event.kind else {
      preconditionFailure("Passed the wrong kind of event to \(#function) (expected valueAttached, got \(event.kind)). \(fileABugMessage)")
    }
    if attachment.fileSystemPath != nil {
      // Somebody already saved this attachment. This isn't necessarily a logic
      // error in the testing library, but it probably means we shouldn't save
      // it again. Suppress the event.
      return false
    }

    do {
      // Write the attachment.
      var attachment = attachment
      attachment.fileSystemPath = try attachment.write(toFileInDirectoryAtPath: attachmentsPath)

      // Update the event before returning and continuing to handle it.
      event.kind = .valueAttached(attachment)
      return true
    } catch {
      // Record the error as an issue and suppress the event.
      let sourceContext = SourceContext(backtrace: .current(), sourceLocation: attachment.sourceLocation)
      Issue(kind: .valueAttachmentFailed(error), severity: .warning, comments: [], sourceContext: sourceContext).record(configuration: self)
      return false
    }
  }
}
#endif
