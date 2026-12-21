//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2024 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

internal import _TestingInternals

#if !SWT_NO_PIPES
#if SWT_NO_FILE_IO
#error("Platform-specific misconfiguration: support for (anonymous) pipes requires support for file I/O")
#endif
#endif

#if !SWT_NO_FILE_IO
/// A type representing a file handle.
///
/// Instances of this type abstract away the C `FILE *` type for Swift.
///
/// Whether or not a particular C file handle is safe to use concurrently is
/// platform- and file-specific. The testing library assumes that the standard
/// I/O file handles are generally concurrency-safe as implemented on supported
/// platforms.
///
/// This type is not part of the public interface of the testing library.
@safe struct FileHandle: ~Copyable, Sendable {
  /// The underlying C file handle.
  private nonisolated(unsafe) var _fileHandle: SWT_FILEHandle

  /// Whether or not to close `_fileHandle` when this instance is deinitialized.
  private var _closeWhenDone: Bool

  // The value of stdout or stderr might change over time on some platforms, so
  // these properties need to be computed each time. Fortunately, creating a new
  // instance of this type from an existing C file handle is cheap.

  /// The C standard output stream.
  static var stdout: Self {
    unsafe Self(unsafeCFILEHandle: swt_stdout(), closeWhenDone: false)
  }

  /// The C standard error stream.
  static var stderr: Self {
    unsafe Self(unsafeCFILEHandle: swt_stderr(), closeWhenDone: false)
  }

  /// Options to apply when opening a file.
  ///
  /// An instance of this type does _not_ represent a value of type `mode_t`.
  /// Use its ``stringValue`` property to get a string you can pass to `fopen()`
  /// and related functions.
  struct OpenOptions: RawRepresentable, OptionSet {
    var rawValue: Int

    /// The file should be opened for reading.
    ///
    /// This option is equivalent to the `"r"` character or `O_RDONLY`. If you
    /// also specify ``writeAccess``, the two options combined are equivalent to
    /// the `"w+"` characters or `O_RDWR`.
    static var readAccess: Self { .init(rawValue: 1 << 0) }

    /// The file should be opened for writing.
    ///
    /// This option is equivalent to the `"w"` character or `O_WRONLY`. If you
    /// also specify ``readAccess``, the two options combined are equivalent to
    /// the `"w+"` characters or `O_RDWR`.
    static var writeAccess: Self { .init(rawValue: 1 << 1) }

    /// The underlying file descriptor or handle should be inherited by any
    /// child processes created by the current process.
    ///
    /// By default, the resulting file handle is not inherited by any child
    /// processes (that is, `FD_CLOEXEC` is set on POSIX-like systems and
    /// `HANDLE_FLAG_INHERIT` is cleared on Windows.).
    ///
    /// This option is equivalent to the `"e"` character (`"N"` on Windows) or
    /// `O_CLOEXEC` (`_O_NOINHERIT` on Windows).
    static var inheritedByChild: Self { .init(rawValue: 1 << 2) }

    /// The file must be created when opened.
    ///
    /// When you use this option and a file already exists at the given path
    /// when you try to open it, the testing library throws an error equivalent
    /// to `EEXIST`.
    ///
    /// This option is equivalent to the `"x"` character or `O_CREAT | O_EXCL`.
    static var creationRequired: Self { .init(rawValue: 1 << 3) }

    /// The string representation of this instance, suitable for passing to
    /// `fopen()` and related functions.
    var stringValue: String {
      var result = ""
      result.reserveCapacity(8)

      if contains(.writeAccess) {
        result.append("w")
      } else if contains(.readAccess) {
        result.append("r")
      }
      // Always open files in binary mode, not text mode.
      result.append("b")

      if contains(.readAccess) && contains(.writeAccess) {
        result.append("+")
      }

      if contains(.creationRequired) {
        result.append("x")
      }

      if !contains(.inheritedByChild) {
#if os(Windows)
        // On Windows, "N" is used rather than "e" to signify that a file
        // handle is not inherited.
        result.append("N")
#else
        result.append("e")
#endif
      }

#if DEBUG
      assert(result.isContiguousUTF8, "Constructed a file mode string '\(result)' that isn't UTF-8.")
#endif

      return result
    }
  }

  /// Initialize an instance of this type by opening a file at the given path
  /// with the given options.
  ///
  /// - Parameters:
  ///   - path: The path to open.
  ///   - options: The options to open `path` with.
  ///
  /// - Throws: Any error preventing the stream from being opened.
  init(atPath path: String, options: OpenOptions) throws(CError) {
#if os(Windows)
    // Special-case CONOUT$ to map to stdout. This way, if somebody specifies
    // CONOUT$ as the target path for XML or JSON output from `swift test`,
    // output will be correctly interleaved with writes to `stdout`. If we don't
    // do this, the file will open successfully but will be opened in text mode
    // (even if we ask for binary mode), will wrap at the virtual console's
    // column limit, and won't share a file lock with the C `stdout` handle.
    //
    // To our knowledge, this sort of special-casing is not required on
    // POSIX-like platforms (i.e. when opening "/dev/stdout"), but it can be
    // adapted for use there if some POSIX-like platform does need it.
    if path == "CONOUT$" && options.contains(.writeAccess) {
      self = .stdout
      return
    }

    // Windows deprecates fopen() as insecure, so call _wfopen_s() instead.
    let fileHandle = try path.withCString(encodedAs: UTF16.self) { path throws(CError) in
      try options.stringValue.withCString(encodedAs: UTF16.self) { mode throws(CError) in
        var file: SWT_FILEHandle?
        let result = unsafe _wfopen_s(&file, path, mode)
        guard let file = unsafe file, result == 0 else {
          throw CError(rawValue: result)
        }
        return unsafe file
      }
    }
#else
    guard let fileHandle = unsafe fopen(path, options.stringValue) else {
      throw CError(rawValue: swt_errno())
    }
#endif
    unsafe self.init(unsafeCFILEHandle: fileHandle, closeWhenDone: true)
  }

  /// Initialize an instance of this type to read from the given path.
  ///
  /// - Parameters:
  ///   - path: The path to read from.
  ///   - options: The options to open the file in. ``OpenOptions/readAccess``
  ///     is added to this value automatically.
  ///
  /// - Throws: Any error preventing the stream from being opened.
  ///
  /// By default, the resulting file handle is not inherited by any child
  /// processes (that is, `FD_CLOEXEC` is set on POSIX-like systems and
  /// `HANDLE_FLAG_INHERIT` is cleared on Windows.).
  init(forReadingAtPath path: String, options: OpenOptions = []) throws(CError) {
    try self.init(atPath: path, options: options.union(.readAccess))
  }

  /// Initialize an instance of this type to write to the given path.
  ///
  /// - Parameters:
  ///   - path: The path to write to.
  ///   - options: The options to open the file in. ``OpenOptions/writeAccess``
  ///     is added to this value automatically.
  ///
  /// - Throws: Any error preventing the stream from being opened.
  ///
  /// By default, the resulting file handle is not inherited by any child
  /// processes (that is, `FD_CLOEXEC` is set on POSIX-like systems and
  /// `HANDLE_FLAG_INHERIT` is cleared on Windows.).
  init(forWritingAtPath path: String, options: OpenOptions = []) throws(CError) {
    try self.init(atPath: path, options: options.union(.writeAccess))
  }

  /// Initialize an instance of this type with an existing C file handle.
  ///
  /// - Parameters:
  ///   - fileHandle: The C file handle to wrap. The caller is responsible for
  ///     ensuring that this file handle is open in the expected mode and that
  ///     another part of the system won't close it.
  ///   - closeWhenDone: Whether or not to close `fileHandle` when the resulting
  ///     instance is deinitialized. The caller is responsible for ensuring that
  ///     there are no other references to `fileHandle` when passing `true`.
  @unsafe init(unsafeCFILEHandle fileHandle: SWT_FILEHandle, closeWhenDone: Bool) {
    unsafe _fileHandle = fileHandle
    _closeWhenDone = closeWhenDone
  }

  /// Initialize an instance of this type with an existing POSIX file descriptor.
  ///
  /// - Parameters:
  ///   - fd: The POSIX file descriptor to wrap. The caller is responsible for
  ///     ensuring that this file descriptor is open in the expected mode and
  ///     that another part of the system won't close it.
  ///   - options: The options `fd` was opened with.
  ///
  /// - Throws: Any error preventing the stream from being opened.
  ///
  /// The resulting file handle takes ownership of `fd` and closes it when it is
  /// deinitialized or if an error is thrown from this initializer.
  @unsafe init(unsafePOSIXFileDescriptor fd: consuming CInt, options: OpenOptions) throws(CError) {
#if os(Windows)
    let fileHandle = unsafe _fdopen(fd, options.stringValue)
#else
    let fileHandle = unsafe fdopen(fd, options.stringValue)
#endif
    guard let fileHandle = unsafe fileHandle else {
      let errorCode = swt_errno()
      Self._close(fd)
      throw CError(rawValue: errorCode)
    }
    unsafe self.init(unsafeCFILEHandle: fileHandle, closeWhenDone: true)
  }

  deinit {
    if _closeWhenDone {
      unsafe fclose(_fileHandle)
    }
  }

  /// Close this file handle.
  ///
  /// This function effectively deinitializes the file handle.
  ///
  /// - Warning: This function closes the underlying C file handle even if
  ///   `closeWhenDone` was `false` when this instance was initialized. Callers
  ///   must take care not to close file handles they do not own.
  consuming func close() {
    _closeWhenDone = true
  }

  /// Close a file descriptor.
  ///
  /// - Parameters:
  ///   - fd: The file descriptor to close. If the value of this argument is
  ///     less than `0`, this function does nothing.
  private static func _close(_ fd: CInt) {
    if fd >= 0 {
#if os(Windows)
      _TestingInternals._close(fd)
#else
      _TestingInternals.close(fd)
#endif
    }
  }

  /// Call a function and pass the underlying C file handle to it.
  ///
  /// - Parameters:
  ///   - body: A function to call.
  ///
  /// - Returns: Whatever is returned by `body`.
  ///
  /// - Throws: Whatever is thrown by `body`.
  ///
  /// Use this function when calling C I/O interfaces such as `fputs()` on the
  /// underlying C file handle.
  ///
  /// @Comment {
  ///   This function is considered memory-safe because its implementation
  ///   performs no unsafe operations of its own, though it calls through to
  ///   `body` which may or may not be safe, and which must not allow the file
  ///   handle passed to it to escape.
  /// }
  @safe borrowing func withUnsafeCFILEHandle<R, E>(_ body: (borrowing SWT_FILEHandle) throws(E) -> R) throws(E) -> R {
    unsafe try body(_fileHandle)
  }

  /// Call a function and pass the underlying POSIX file descriptor to it.
  ///
  /// - Parameters:
  ///   - body: A function to call.
  ///
  /// - Returns: Whatever is returned by `body`.
  ///
  /// - Throws: Whatever is thrown by `body`.
  ///
  /// Use this function when calling interfaces on the underlying C file handle
  /// that require a file descriptor instead of the standard `FILE *`
  /// representation. If the file handle cannot be converted to a file
  /// descriptor, `nil` is passed to `body`.
  ///
  /// @Comment {
  ///   This function is considered memory-safe because its implementation
  ///   performs no unsafe operations of its own, though it calls through to
  ///   `body` which may or may not be safe, and which must not allow the file
  ///   descriptor passed to it to escape.
  /// }
  @safe borrowing func withUnsafePOSIXFileDescriptor<R, E>(_ body: (borrowing CInt?) throws(E) -> R) throws(E) -> R {
    try withUnsafeCFILEHandle { handle throws(E) in
#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android) || os(WASI)
      let fd = unsafe fileno(handle)
#elseif os(Windows)
      let fd = unsafe _fileno(handle)
#else
#warning("Platform-specific implementation missing: cannot get file descriptor from a file handle")
      let fd: CInt = -1
#endif

      if Bool(fd >= 0) {
        return try body(fd)
      }
      return try body(nil)
    }
  }

#if os(Windows)
  /// Initialize an instance of this type with an existing Windows file handle.
  ///
  /// - Parameters:
  ///   - handle: The Windows file handle to wrap. The caller is responsible for
  ///     ensuring that this file handle is open in the expected mode and that
  ///     another part of the system won't close it.
  ///   - options: The options `handle` was opened with.
  ///
  /// - Throws: Any error preventing the stream from being opened.
  ///
  /// The resulting file handle takes ownership of `handle` and closes it when
  /// it is deinitialized or if an error is thrown from this initializer.
  @unsafe init(unsafeWindowsHANDLE handle: consuming HANDLE, options: OpenOptions) throws(CError) {
    var flags: CInt = _O_BINARY
    switch (options.contains(.readAccess), options.contains(.writeAccess)) {
    case (true, true):
      flags |= _O_RDWR
    case (true, false):
      flags |= _O_RDONLY
    case (false, true):
      flags |= _O_WRONLY
    case (false, false):
      break
    }
    if !options.contains(.inheritedByChild) {
      flags |= _O_NOINHERIT
    }

    let fd = _open_osfhandle(Int(bitPattern: handle), flags)
    guard fd >= 0 else {
      let errorCode = swt_errno()
      _ = unsafe CloseHandle(handle)
      throw CError(rawValue: errorCode)
    }

    unsafe try self.init(unsafePOSIXFileDescriptor: fd, options: options)
  }

  /// Call a function and pass the underlying Windows file handle to it.
  ///
  /// - Parameters:
  ///   - body: A function to call.
  ///
  /// - Returns: Whatever is returned by `body`.
  ///
  /// - Throws: Whatever is thrown by `body`.
  ///
  /// Use this function when calling interfaces on the underlying C file handle
  /// that require the file's `HANDLE` representation instead of the standard
  /// `FILE *` representation. If the file handle cannot be converted to a
  /// Windows handle, `nil` is passed to `body`.
  ///
  /// @Comment {
  ///   This function is considered memory-safe because its implementation
  ///   performs no unsafe operations of its own, though it calls through to
  ///   `body` which may or may not be safe, and which must not allow the
  ///   Windows handle passed to it to escape.
  /// }
  @safe borrowing func withUnsafeWindowsHANDLE<R, E>(_ body: (borrowing HANDLE?) throws(E) -> R) throws(E) -> R {
    try withUnsafePOSIXFileDescriptor { fd throws(E) in
      guard let fd else {
        return try body(nil)
      }
      var handle = unsafe HANDLE(bitPattern: _get_osfhandle(fd))
      if unsafe handle == INVALID_HANDLE_VALUE || handle == .init(bitPattern: -2) {
        unsafe handle = nil
      }
      return unsafe try body(handle)
    }
  }
#endif

  /// Call a function while holding the file handle's lock.
  ///
  /// - Parameters:
  ///   - body: A function to call.
  ///
  /// - Returns: Whatever is returned by `body`.
  ///
  /// - Throws: Whatever is thrown by `body`.
  ///
  /// This function uses `flockfile()` and `funlockfile()` to synchronize access
  /// to the underlying file. It can be used when, for example, write operations
  /// are split across multiple calls but must not be interleaved with writes on
  /// other threads.
  borrowing func withLock<R, E>(_ body: () throws(E) -> R) throws(E) -> R {
    try withUnsafeCFILEHandle { handle throws(E) in
#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android)
      unsafe flockfile(handle)
      defer {
        unsafe funlockfile(handle)
      }
#elseif os(Windows)
      unsafe _lock_file(handle)
      defer {
        unsafe _unlock_file(handle)
      }
#elseif os(WASI)
      // No file locking on WASI yet.
#else
#warning("Platform-specific implementation missing: cannot lock a file handle")
#endif
      return try body()
    }
  }

  /// Throw the current C error.
  ///
  /// - Throws: The current C error.
  ///
  /// This function throws the current C error (even if `0`) unless it is equal
  /// to `EINTR` (on platforms that define it). If the current error is `EINTR`,
  /// the function returns normally; the caller should then retry the current
  /// operation in whole or in part.
  ///
  /// This function does not call `ferror()` or `feof()`. It assumes the caller
  /// has already called `ferror()` and determined an error has occurred.
  private func _throwIfNeeded() throws(CError) {
    let errorCode = swt_errno()
#if DEBUG
    precondition(errorCode != 0, "Attempted to throw C error code 0 from a file operation. \(fileABugMessage)")
#endif
#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android) || os(WASI)
    let isEINTR = (errorCode == EINTR)
#else
    let isEINTR = Bool(false)
#endif
    guard isEINTR else {
      throw CError(rawValue: errorCode)
    }
    withUnsafeCFILEHandle { unsafe clearerr($0) }
  }
}

// MARK: - Reading

extension FileHandle {
  /// Read to the end of the file handle.
  ///
  /// - Returns: A copy of the contents of the file handle starting at the
  ///   current offset and ending at the end of the file.
  ///
  /// - Throws: Any error that occurred while reading the file.
  func readToEnd() throws(CError) -> ContiguousArray<UInt8> {
    var result = ContiguousArray<UInt8>()

    // If possible, reserve enough space in the resulting buffer to contain
    // the contents of the file being read.
    var size: Int?
#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android) || os(WASI)
    withUnsafePOSIXFileDescriptor { fd in
      var s = stat()
      if let fd, unsafe 0 == fstat(fd, &s) {
        size = Int(exactly: s.st_size)
      }
    }
#elseif os(Windows)
    withUnsafeWindowsHANDLE { handle in
      var liSize = LARGE_INTEGER(QuadPart: 0)
      if let handle = unsafe handle, unsafe GetFileSizeEx(handle, &liSize) {
        size = Int(exactly: unsafe liSize.QuadPart)
      }
    }
#endif
    if let size, size > 0 {
      result.reserveCapacity(size)
    }

    try withLock { () throws(CError) in
      try withUnsafeCFILEHandle { file throws(CError) in
        try withTemporaryAllocation(of: UInt8.self, capacity: 1024) { buffer throws(CError) in
          repeat {
            let countRead = unsafe buffer.withUnsafeMutableBufferPointer { buffer, initializedCount in
              initializedCount = unsafe fread(buffer.baseAddress!, MemoryLayout<UInt8>.stride, buffer.count, file)
              return initializedCount
            }
            if unsafe 0 != ferror(file) {
              try _throwIfNeeded()
            }
            if countRead > 0 {
              result.append(contentsOf: buffer.span)
            }
          } while unsafe 0 == feof(file)
        }
      }
    }

    return result
  }

  /// Read until a character that matches the given predicate.
  ///
  /// - Parameters:
  ///   - isTerminator: A predicate function that is called for each byte read
  ///     from the file stream. If it returns `true`, the read ends.
  ///
  /// - Returns: A tuple containing: a copy of the contents of the file handle
  ///   starting at the current offset and ending at either the end of the file
  ///   stream or the first byte that matches `isTerminator`; and the terminator
  ///   byte if one was encountered.
  ///
  /// - Throws: Any error that occurred while reading the file, or any error
  ///   thrown by `isTerminator`.
  func read<E>(until isTerminator: (UInt8) throws(E) -> Bool) throws(any Error) -> (bytesRead: ContiguousArray<UInt8>, terminator: UInt8?) {
    var bytesRead = ContiguousArray<UInt8>()
    var terminator: UInt8?

    try withLock {
      try withUnsafeCFILEHandle { file in
        // We're already holding the file's lock, so avoid locking for each
        // byte we read if the platform supports it.
#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android)
        let fgetc = unsafe getc_unlocked
#elseif os(Windows)
        let fgetc = unsafe _fgetc_nolock
#endif

        repeat {
          if let byteRead = UInt8(exactly: unsafe fgetc(file)) {
            if try isTerminator(byteRead) {
              terminator = byteRead
            } else {
              bytesRead.append(byteRead)
            }
          } else if unsafe 0 != ferror(file) {
            try _throwIfNeeded()
          }
        } while terminator == nil && (unsafe 0 == feof(file))
      }
    }

    return (bytesRead, terminator)
  }
}

// MARK: - Writing

extension FileHandle {
  /// Write a sequence of bytes to this file handle.
  ///
  /// - Parameters:
  ///   - bytes: The bytes to write. This untyped buffer is interpreted as a
  ///     sequence of `UInt8` values.
  ///   - flushAfterward: Whether or not to flush the file (with `fflush()`)
  ///     after writing. If `true`, `fflush()` is called even if an error
  ///     occurred while writing.
  ///
  /// - Throws: Any error that occurred while writing `bytes`. If an error
  ///   occurs while flushing the file, it is not thrown.
  func write(_ bytes: Span<UInt8>, flushAfterward: Bool = true) throws(CError) {
    try withUnsafeCFILEHandle { file throws(CError) in
      defer {
        if flushAfterward {
          _ = unsafe fflush(file)
        }
      }

      try withLock { () throws(CError) in
        var bytes = bytes
        while bytes.count > 0 {
          let countWritten = bytes.withUnsafeBufferPointer { bytes in
            unsafe fwrite(bytes.baseAddress!, MemoryLayout<UInt8>.stride, bytes.count, file)
          }
          if countWritten < bytes.count {
            try _throwIfNeeded()
          }
          bytes = bytes.extracting(droppingFirst: countWritten)
        }
      }
    }
  }

  /// Write a sequence of bytes to this file handle.
  ///
  /// - Parameters:
  ///   - bytes: The bytes to write. This untyped buffer is interpreted as a
  ///     sequence of `UInt8` values.
  ///   - flushAfterward: Whether or not to flush the file (with `fflush()`)
  ///     after writing. If `true`, `fflush()` is called even if an error
  ///     occurred while writing.
  ///
  /// - Throws: Any error that occurred while writing `bytes`. If an error
  ///   occurs while flushing the file, it is not thrown.
  func write(_ bytes: RawSpan, flushAfterward: Bool = true) throws(CError) {
    try write(Span(viewing: bytes), flushAfterward: flushAfterward)
  }

  /// Write a single byte to this file handle.
  ///
  /// - Parameters:
  ///   - byte: The byte to write.
  ///   - flushAfterward: Whether or not to flush the file (with `fflush()`)
  ///     after writing. If `true`, `fflush()` is called even if an error
  ///     occurred while writing.
  ///
  /// - Throws: Any error that occurred while writing `bytes`. If an error
  ///   occurs while flushing the file, it is not thrown.
  func write(_ byte: UInt8, flushAfterward: Bool = true) throws(CError) {
    try withUnsafeCFILEHandle { file throws(CError) in
      defer {
        if flushAfterward {
          _ = unsafe fflush(file)
        }
      }

      var byteWritten = false
      while !byteWritten {
        if unsafe EOF == fputc(CInt(byte), file) {
          try _throwIfNeeded()
        } else {
          byteWritten = true
        }
      }
    }
  }

  /// Write a string to this file handle.
  ///
  /// - Parameters:
  ///   - string: The string to write.
  ///   - flushAfterward: Whether or not to flush the file (with `fflush()`)
  ///     after writing. If `true`, `fflush()` is called even if an error
  ///     occurred while writing.
  ///
  /// - Throws: Any error that occurred while writing `string`. If an error
  ///   occurs while flushing the file, it is not thrown.
  ///
  /// `string` is converted to a UTF-8 C string and written to this file handle.
  func write(_ string: String, flushAfterward: Bool = true) throws(CError) {
#if os(anyAppleOS)
    var string = string
    try string.withUTF8 { string throws(CError) in
      try write(unsafe string.span, flushAfterward: flushAfterward)
    }
#else
    try write(string.utf8Span.span, flushAfterward: flushAfterward)
#endif
  }
}

#if !SWT_NO_PIPES
// MARK: - Pipes

extension FileHandle {
#if (os(anyAppleOS) || os(Linux)) && !SWT_NO_DYNAMIC_LINKING
  /// Create a pipe with flags.
  ///
  /// On Apple platforms, this function declaration is provided because
  /// `pipe2()` requires a newer SDK than is currently available in Swift's CI
  /// systems.
  ///
  /// On Linux, this function declaration is provided because `pipe2()` is only
  /// declared if `_GNU_SOURCE` is set, but setting it causes build errors due
  /// to conflicts with Swift's Glibc module.
  private static let _pipe2 = unsafe symbol(named: "pipe2").map {
    unsafe castCFunction(at: $0, to: (@convention(c) (UnsafeMutablePointer<CInt>, CInt) -> CInt).self)
  }
#endif

  /// A wrapper around either `pipe2()` or `pipe()` that passes `O_CLOEXEC` (or
  /// sets `FD_CLOEXEC`).
  ///
  /// - Parameters:
  ///   - fds: An output span over two integers. On successful return,
  ///   	initialized to two file descriptors (as per `pipe2()` and `pipe()`).
  ///
  /// - Returns: On success, `0`. On failure, any other value. Check `errno` for
  ///   more information about the failure that occurred.
  ///
  /// This function abstracts away the platform-specific differences in
  /// availability for `pipe2()`. On Windows, it calls `_pipe()` and passes
  /// `_O_NOINHERIT` (Windows' equivalent of `O_CLOEXEC`).
  private static func _pipeWithO_CLOEXEC(_ fds: inout OutputSpan<CInt>) -> CInt {
    func call(_ fds: inout OutputSpan<CInt>, _ pipe: (UnsafeMutablePointer<CInt>) -> CInt) -> CInt {
      unsafe fds.withUnsafeMutableBufferPointer { fds, initializedCount in
        let result = unsafe pipe(fds.baseAddress!)
        if result == 0 {
          initializedCount = min(2, fds.count)
        }
        return result
      }
    }
#if os(Windows)
    return unsafe call(&fds) { unsafe _pipe($0, 0, _O_BINARY | _O_NOINHERIT) }
#else
    func simulatePipe2Call(_ fds: inout OutputSpan<CInt>) -> CInt {
      // pipe2() is not available. Use pipe() instead and simulate O_CLOEXEC to
      // the best of our ability.
      let result = unsafe call(&fds) { unsafe pipe($0) }
      guard result == 0 else {
        return result
      }
      do {
        unsafe try setFD_CLOEXEC(true, onFileDescriptor: fds[0])
        unsafe try setFD_CLOEXEC(true, onFileDescriptor: fds[1])
      } catch {
        // Failed to set FD_CLOEXEC on either end of the pipe. This failure is
        // unexpected and may in practice be unreachable.
        _close(fds[0])
        _close(fds[1])
        fds.removeAll()
        return -1
      }
      return 0
    }

#if os(anyAppleOS) || os(Linux)
#if !SWT_NO_DYNAMIC_LINKING
    if let _pipe2 = unsafe _pipe2 {
      return unsafe call(&fds) { unsafe _pipe2($0, O_CLOEXEC) }
    }
#endif
    return simulatePipe2Call(&fds)
#elseif os(FreeBSD) || os(OpenBSD) || os(Android)
    // These platforms implement pipe2() without constraints.
    return unsafe call(&fds) { unsafe pipe2($0, O_CLOEXEC) }
#else
#warning("Platform-specific implementation missing: cannot call pipe2()")
    return simulatePipe2Call(&fds)
#endif
#endif
  }

  /// Make a pipe connecting two new file handles.
  ///
  /// - Parameters:
  ///   - readEnd: On successful return, set to a file handle that can read
  ///     bytes written to `writeEnd`. On failure, set to `nil`.
  ///   - writeEnd: On successful return, set to a file handle that can write
  ///     bytes read by `writeEnd`. On failure, set to `nil`.
  ///
  /// - Throws: Any error preventing creation of the pipe or corresponding file
  ///   handles. If an error occurs, both `readEnd` and `writeEnd` are set to
  ///   `nil` to avoid an inconsistent state.
  ///
  /// - Bug: This function should return a tuple containing the file handles
  ///   instead of returning them via `inout` arguments. Swift does not support
  ///   tuples with move-only elements. ([104669935](rdar://104669935))
  ///
  /// By default, the resulting file handles are not inherited by any child
  /// processes (that is, `FD_CLOEXEC` is set on POSIX-like systems and
  /// `HANDLE_FLAG_INHERIT` is cleared on Windows.).
  static func makePipe(readEnd: inout FileHandle?, writeEnd: inout FileHandle?) throws(CError) {
    var (fdReadEnd, fdWriteEnd) = try withTemporaryAllocation(of: CInt.self, capacity: 2) { fds throws(CError) in
      guard 0 == _pipeWithO_CLOEXEC(&fds) else {
        throw CError(rawValue: swt_errno())
      }
      return (fds[0], fds[1])
    }
    defer {
      Self._close(fdReadEnd)
      Self._close(fdWriteEnd)
    }

    do throws(CError) {
      defer {
        fdReadEnd = -1
      }
      unsafe try readEnd = FileHandle(unsafePOSIXFileDescriptor: fdReadEnd, options: .readAccess)
      defer {
        fdWriteEnd = -1
      }
      unsafe try writeEnd = FileHandle(unsafePOSIXFileDescriptor: fdWriteEnd, options: .writeAccess)
    } catch {
      // Don't leak file handles! Ensure we've cleared both pointers before
      // returning so the state is consistent in the caller.
      readEnd = nil
      writeEnd = nil

      throw error
    }
  }
}
#endif

// MARK: - Attributes

extension FileHandle {
  /// Is this file handle a TTY or PTY?
  var isTTY: Bool {
#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android) || os(WASI)
    // If stderr is a TTY and TERM is set, that's good enough for us.
    withUnsafePOSIXFileDescriptor { fd in
      if let fd, 0 != isatty(fd), let term = Environment.variable(named: "TERM"), !term.isEmpty {
        return true
      }
      return false
    }
#elseif os(Windows)
    // If there is a console buffer associated with the file handle, then it's a
    // console.
    return withUnsafeWindowsHANDLE { handle in
      guard let handle = unsafe handle else {
        return false
      }
      var screenBufferInfo = CONSOLE_SCREEN_BUFFER_INFO()
      return unsafe GetConsoleScreenBufferInfo(handle, &screenBufferInfo)
    }
#else
#warning("Platform-specific implementation missing: cannot tell if a file is a TTY")
    return false
#endif
  }

#if !SWT_NO_PIPES
  /// Is this file handle a pipe or FIFO?
  var isPipe: Bool {
#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android)
    withUnsafePOSIXFileDescriptor { fd in
      guard let fd else {
        return false
      }
      var statStruct = stat()
      return (unsafe 0 == fstat(fd, &statStruct) && swt_S_ISFIFO(mode_t(statStruct.st_mode)))
    }
#elseif os(Windows)
    return withUnsafeWindowsHANDLE { handle in
      guard let handle = unsafe handle else {
        return false
      }
      return unsafe FILE_TYPE_PIPE == GetFileType(handle)
    }
#else
#warning("Platform-specific implementation missing: cannot tell if a file is a pipe")
    return false
#endif
  }
#endif
}

// MARK: - General path utilities

/// Append a path component to a path.
///
/// - Parameters:
///   - pathComponent: The path component to append.
///   - path: The path to which `pathComponent` should be appended.
///
/// - Returns: The full path to `pathComponent`, or `nil` if the resulting
///   string could not be created.
func appendPathComponent(_ pathComponent: String, to path: String) -> String {
#if os(Windows)
  path.withCString(encodedAs: UTF16.self) { path in
    pathComponent.withCString(encodedAs: UTF16.self) { pathComponent in
      unsafe withUnsafeTemporaryAllocation(of: CWideChar.self, capacity: (wcslen(path) + wcslen(pathComponent)) * 2 + 1) { buffer in
        _ = unsafe wcscpy_s(buffer.baseAddress, buffer.count, path)
        _ = unsafe PathCchAppendEx(buffer.baseAddress, buffer.count, pathComponent, ULONG(PATHCCH_ALLOW_LONG_PATHS.rawValue))
        return unsafe (String.decodeCString(buffer.baseAddress, as: UTF16.self)?.result)!
      }
    }
  }
#else
  "\(path)/\(pathComponent)"
#endif
}

/// Check if a file exists at a given path.
///
/// - Parameters:
///   - path: The path to check.
///
/// - Returns: Whether or not the path `path` exists on disk.
func fileExists(atPath path: String) -> Bool {
#if os(Windows)
  path.withCString(encodedAs: UTF16.self) { path in
    unsafe PathFileExistsW(path)
  }
#else
  unsafe 0 == access(path, F_OK)
#endif
}

/// Resolve a relative path or a path containing symbolic links to a canonical
/// absolute path.
///
/// - Parameters:
///   - path: The path to resolve.
///
/// - Returns: A fully resolved copy of `path`. If `path` is already fully
///   resolved, the resulting string may differ slightly but refers to the same
///   file system object. If the path could not be resolved, returns `nil`.
func canonicalizePath(_ path: String) -> String? {
#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android) || os(WASI)
  path.withCString { path in
    if let resolvedCPath = unsafe realpath(path, nil) {
      defer {
        unsafe free(resolvedCPath)
      }
      return unsafe String(validatingCString: resolvedCPath)
    }
    return nil
  }
#elseif os(Windows)
  path.withCString(encodedAs: UTF16.self) { path in
    if let resolvedCPath = unsafe _wfullpath(nil, path, 0) {
      defer {
        unsafe free(resolvedCPath)
      }
      return unsafe String.decodeCString(resolvedCPath, as: UTF16.self)?.result
    }
    return nil
  }
#else
#warning("Platform-specific implementation missing: cannot resolve paths")
  return nil
#endif
}

#if os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD) || os(Android)
/// Set the given file descriptor's `FD_CLOEXEC` flag.
///
/// - Parameters:
///   - flag: The new value of `fd`'s `FD_CLOEXEC` flag.
///   - fd: The file descriptor.
///
/// - Throws: Any error that occurred while setting the flag.
@unsafe func setFD_CLOEXEC(_ flag: Bool, onFileDescriptor fd: CInt) throws(CError) {
  switch swt_getfdflags(fd) {
  case -1:
    // An error occurred reading the flags for this file descriptor.
    throw CError(rawValue: swt_errno())
  case let oldValue:
    let newValue = if flag {
      oldValue | FD_CLOEXEC
    } else {
      oldValue & ~FD_CLOEXEC
    }
    if oldValue == newValue {
      // No need to make a second syscall as nothing has changed.
      return
    }
    if -1 == swt_setfdflags(fd, newValue) {
      // An error occurred setting the flags for this file descriptor.
      throw CError(rawValue: swt_errno())
    }
  }
}
#endif

/// The path to the root directory of the boot volume.
///
/// On Windows, this string is usually of the form `"C:\"`. On UNIX-like
/// platforms, it is always equal to `"/"`.
let rootDirectoryPath: String = {
#if os(Windows)
  var result: String?

  // The boot volume is, except in some legacy scenarios, the volume that
  // contains the system Windows directory. For an explanation of the difference
  // between the Windows directory and the _system_ Windows directory, see
  // https://devblogs.microsoft.com/oldnewthing/20140723-00/?p=423 .
  let count = GetSystemWindowsDirectoryW(nil, 0)
  if count > 0 {
    withUnsafeTemporaryAllocation(of: CWideChar.self, capacity: Int(count) + 1) { buffer in
      _ = unsafe GetSystemWindowsDirectoryW(buffer.baseAddress!, UINT(buffer.count))
      let rStrip = unsafe PathCchStripToRoot(buffer.baseAddress!, buffer.count)
      if rStrip == S_OK || rStrip == S_FALSE {
        result = unsafe String.decodeCString(buffer.baseAddress!, as: UTF16.self)?.result
      }
    }
  }

  // If we weren't able to get a path, fall back to "C:\" on the assumption that
  // it's the common case and most likely correct.
  return result ?? #"C:\"#
#else
  return "/"
#endif
}()
#endif
