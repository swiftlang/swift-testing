//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if !defined(SWIFT_TESTING_EMBEDDED_PLATFORM_H)
#define SWIFT_TESTING_EMBEDDED_PLATFORM_H

/// This header includes declarations, but not definitions, of functions that
/// the testing library needs defined when built for Embedded Swift.
///
/// This header augments the set of declarations in the Swift runtime's Platform
/// Abstraction Layer, which can be found [here](https://github.com/swiftlang/swift/blob/main/stdlib/public/EmbeddedPlatform/swift/EmbeddedPlatform.h).
///
/// This header can be used independently of the testing library's sources, so
/// it does not directly reference any of the private headers in the testing
/// library's repository.

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#if defined(__cplusplus)
#define SWIFT_TESTING_EXTERN extern "C"
#else
#define SWIFT_TESTING_EXTERN extern
#endif

#if defined(__has_attribute)
#define SWIFT_TESTING_COMPILER_HAS_ATTRIBUTE(ATTRIBUTE) __has_attribute(ATTRIBUTE)
#else
#define SWIFT_TESTING_COMPILER_HAS_ATTRIBUTE(ATTRIBUTE) 0
#endif

#if defined(__has_feature)
#define SWIFT_TESTING_COMPILER_HAS_FEATURE(FEATURE) __has_feature(FEATURE)
#else
#define SWIFT_TESTING_COMPILER_HAS_FEATURE(FEATURE) 0
#endif

#if SWIFT_TESTING_COMPILER_HAS_ATTRIBUTE(__noreturn__)
#define SWIFT_TESTING_NORETURN __attribute__((__noreturn__))
#else
#define SWIFT_TESTING_NORETURN
#endif

#if SWIFT_TESTING_COMPILER_HAS_ATTRIBUTE(__warn_unused_result__)
#define SWIFT_TESTING_NODISCARD __attribute__((__warn_unused_result__))
#else
#define SWIFT_TESTING_NODISCARD
#endif

#if SWIFT_TESTING_COMPILER_HAS_ATTRIBUTE(__swift_attr__)
#define SWIFT_TESTING_NONISOLATED_UNSAFE __attribute__((__swift_attr__("nonisolated(unsafe)")))
#else
#define SWIFT_TESTING_NONISOLATED_UNSAFE
#endif

#if SWIFT_TESTING_COMPILER_HAS_ATTRIBUTE(__swift_attr__)
#define SWIFT_TESTING_SENDABLE __attribute__((__swift_attr__("@Sendable")))
#else
#define SWIFT_TESTING_SENDABLE
#endif

#if SWIFT_TESTING_COMPILER_HAS_FEATURE(nullability)
#define SWIFT_TESTING_NULLABLE _Nullable
#define SWIFT_TESTING_NONNULL _Nonnull
#else
#define SWIFT_TESTING_NULLABLE
#define SWIFT_TESTING_NONNULL
#endif

/// An attribute that declares a symbol to have weak linkage.
///
/// A _defined_ symbol with weak linkage can be overridden by another symbol
/// with non-weak linkage at link time. This allows us to provide default
/// implementations for functions.
///
/// This definition of "weak linkage" differs from the one used for
/// `__attribute__((__weak_import__))` which some platforms (particularly Apple
/// platforms) use to mark a _declared_ symbol as potentially being unavailable
/// at runtime.
///
/// ## See Also
///
/// - [`__attribute__((__weak__))` on clang.llvm.org](https://clang.llvm.org/docs/AttributeReference.html#weak)
#if SWIFT_TESTING_COMPILER_HAS_ATTRIBUTE(__weak__)
#define SWIFT_TESTING_WEAK __attribute__((__weak__))
#else
#define SWIFT_TESTING_WEAK
#endif

/// Run tests in the current process according to the specified configuration
/// and call a completion handler when the test run ends.
///
/// - Parameters:
///   - argc: The number of command-line arguments at `argv`, as per C's
///     specification of `main()`.
///   - argv: The command-line arguments passed to the process, as per C's
///     specification of `main()`.
///   - envp: The environment variables set in the process, laid out as per the
///     POSIX standard for the `environ` global variable.
///   - context: A pointer to pass to `completionHandler` that can contain any
///     necessary context for that function. The testing library does not
///     dereference this pointer. The caller and completion handler are
///     responsible for managing the addressed memory.
///   - completionHandler: A callback this function calls after finishing a
///     test run.
///
/// This function serves as the entry point to the testing library in Embedded
/// Swift. Call this function in your `main()` function.
///
/// When the test run is finished, this function calls `completionHandler` and
/// passes it a C exit code, representing the overall state of the test run, and
/// the `context` argument.
///
/// - Important: If the process terminates early or abnormally (for example,
///   because test code calls `exit()` or `fatalError()`), the testing library
///   may not have an opportunity to call `completionHandler`.
///
/// The context (thread, task, etc.) in which the testing library calls
/// `completionHandler` is unspecified.
///
/// - Warning: This function's signature is subject to change. This function may
///   be removed in a future update.
///
/// ### Default implementation
///
/// The testing library exports this function by default; you do not need to
/// provide an implementation when you implement the testing library's Platform
/// Abstraction Layer annex.
///
/// ### Passing command-line arguments and environment variables
///
/// You can directly pass the `argc` and `argv` arguments from your C `main()`
/// function to this function. On many platforms, `main()` can be declared with
/// an additional `envp` argument representing the environment block, which you
/// can also pass.
///
/// Alternatively, the testing library can get the program's command-line
/// arguments or environment variables by calling functions from its Platform
/// Abstraction Layer annex instead:
///
/// - If `argc` is `0` or `argv` is `nil`, the testing library calls the
///   function `_swift_testing_getArgcArgv()` to get values for them.
/// - If `envp` is `nil`, the testing library calls the function
/// `_swift_testing_getEnvironment()` to get a value for it.
///
/// - Important: If not `nil`, `argv` and `envp` must remain valid for the
///   lifetime of the program.
SWIFT_TESTING_EXTERN void swift_testing_embeddedMainWithCompletionHandler(int argc, char *SWIFT_TESTING_NONNULL argv[SWIFT_TESTING_NULLABLE], char *SWIFT_TESTING_NULLABLE envp[SWIFT_TESTING_NULLABLE], void *SWIFT_TESTING_NULLABLE context, void (* SWIFT_TESTING_NONNULL SWIFT_TESTING_SENDABLE completionHandler)(void *SWIFT_TESTING_NULLABLE context, int exitCode));

/// Run tests in the current process according to the specified configuration.
///
/// - Parameters:
///   - argc: The number of command-line arguments at `argv`, as per C's
///     specification of `main()`.
///   - argv: The command-line arguments passed to the process, as per C's
///     specification of `main()`.
///   - envp: The environment variables set in the process, laid out as per the
///     POSIX standard for the `environ` global variable.
///
/// This function serves as the entry point to the testing library in Embedded
/// Swift. Call this function in your `main()` function.
///
/// This function does not return. When the test run is finished, this function
/// terminates the current process by calling `_swift_testing_exit()`.
///
/// - Warning: This function's signature is subject to change. This function may
///   be removed in a future update.
///
/// ### Default implementation
///
/// The testing library exports this function by default; you do not need to
/// provide an implementation when you implement the testing library's Platform
/// Abstraction Layer annex.
///
/// ### Passing command-line arguments and environment variables
///
/// You can directly pass the `argc` and `argv` arguments from your C `main()`
/// function to this function. On many platforms, `main()` can be declared with
/// an additional `envp` argument representing the environment block, which you
/// can also pass.
///
/// Alternatively, the testing library can get the program's command-line
/// arguments or environment variables by calling functions from its Platform
/// Abstraction Layer annex instead:
///
/// - If `argc` is `0` or `argv` is `nil`, the testing library calls the
///   function `_swift_testing_getArgcArgv()` to get values for them.
/// - If `envp` is `nil`, the testing library calls the function
/// `_swift_testing_getEnvironment()` to get a value for it.
///
/// - Important: If not `nil`, `argv` and `envp` must remain valid for the
///   lifetime of the program.
SWIFT_TESTING_EXTERN SWIFT_TESTING_NORETURN void swift_testing_embeddedMain(int argc, char *SWIFT_TESTING_NONNULL argv[SWIFT_TESTING_NULLABLE], char *SWIFT_TESTING_NULLABLE envp[SWIFT_TESTING_NULLABLE]);

/// Cancel the currently-running test run started with `swift_testing_embeddedMain()`
/// or `swift_testing_embeddedMainWithCompletionHandler()`.
///
/// This function allows you to cancel the Swift Concurrency task associated
/// with the current test run from a C caller. If there is no test run currently
/// running, this function has no effect. Use this function if your platform
/// implements cancellation using an external mechanism such as an interrupt or
/// keypress and you want to propagate that cancellation to the test run.
///
/// - Warning: This function's signature is subject to change. This function may
///   be removed in a future update.
///
/// ### Default implementation
///
/// The testing library exports this function by default; you do not need to
/// provide an implementation when you implement the testing library's Platform
/// Abstraction Layer annex.
///
/// ### Reference implementations
///
/// If your system is POSIX-compliant, you could poll for the `SIGINT` signal
/// (traditionally raised when the user presses Ctrl+C) in your implementation
/// of `_swift_testing_heartbeat()`:
///
/// ```c
/// static sig_atomic_t testsCancelled = 0;
///
/// static void handleSIGINT(int sig) {
///   // SIGINT was raised. Cancel testing at the next opportunity.
///   testsCancelled = 1;
/// }
///
/// void _swift_testing_heartbeat(void) {
///   if (testsCancelled) {
///     // SIGINT was raised. Cancel testing now.
///     swift_testing_embeddedCancel();
///   }
/// }
///
/// int main(int argc, char *argv[]) {
///   // Set up the signal handler to listen for SIGINT.
///   signal(SIGINT, &handleSIGINT);
///
///   // Begin the test run.
///   swift_testing_embeddedMain(argc, argv, NULL);
/// }
/// ```
///
/// ### Concurrency support
///
/// This function is concurrency-safe, but is not [async-signal-safe](https://pubs.opengroup.org/onlinepubs/9799919799/functions/V2_chap02.html).
/// Do not call this function from within a signal handler.
///
/// ## See Also
///
/// - ``_swift_testing_heartbeat()``
SWIFT_TESTING_EXTERN void swift_testing_embeddedCancel(void);

// MARK: - Process configuration

/// A structure that stores the `argc` and `argv` values returned from
/// `_swift_testing_getArgcArgv()`.
typedef struct swift_testing_argc_argv_t {
  /// The number of arguments passed to the program.
  int argc;

  /// The arguments passed to the program.
  ///
  /// If the value of the ``argc`` field is less than or equal to `0`, the value
  /// of this field is ignored.
  char *SWIFT_TESTING_NONNULL *SWIFT_TESTING_NULLABLE argv SWIFT_TESTING_NONISOLATED_UNSAFE;
} swift_testing_argc_argv_t SWIFT_TESTING_SENDABLE;

/// Get the command-line arguments passed to the current process.
///
/// - Parameters:
///   - outArgcArgv: A pointer to memory large enough to hold an instance of the
///     ``swift_testing_argc_argv_t`` structure. On return, initialized to an
///     instance of that type. The array at `outArgcArgv->argv` and the strings
///     in it must remain valid for the lifetime of the process, and the caller
///     is not responsible for deallocating them.
///
/// - Returns: Whether or not `*outArgcArgv` was successfully initialized. If
///   the function returns `false`, the value of `*outArgcArgv` is undefined and
///   the testing library assumes no command-line arguments were passed to the
///   current process. If the function returns `true`, but `outArgcArgv->argc`
///   is less than or equal to `0`, the testing library acts as if this function
///   returned `false`.
///
/// The testing library uses this function to configure the current process
/// before running any tests. For more information about valid command-line
/// arguments, review the documentation for the `swift test` command.
///
/// ### Default implementation
///
/// The default implementation returns `false`, indicating no command-line
/// arguments are available.
///
/// ### Reference implementations
///
/// An implementation that has access to the command-line arguments of the
/// current process can provide them via this function:
///
/// ```c
/// extern int __argc;
/// extern char *__argv[];
///
/// bool _swift_testing_getArgcArgv(swift_testing_argc_argv_t *outArgcArgv) {
///   outArgcArgv->argc = __argc;
///   outArgcArgv->argv = __argv;
///   return true;
/// }
/// ```
///
/// If your platform does not support command-line arguments, or you cannot get
/// them at runtime, your implementation can return `false`:
///
/// ```c
/// bool _swift_testing_getArgcArgv(swift_testing_argc_argv_t *outArgcArgv) {
///   return false;
/// }
/// ```
///
/// ### Concurrency support
///
/// The testing library calls this function at most once during the lifetime of
/// a test process.
SWIFT_TESTING_EXTERN SWIFT_TESTING_NODISCARD bool _swift_testing_getArgcArgv(swift_testing_argc_argv_t *SWIFT_TESTING_NONNULL outArgcArgv);

/// Get the current process' environment block.
///
/// - Parameters:
///   - outEnvironment: A pointer to memory large enough to hold a C array of C
///     strings. On return, initialized to the environment block of the current
///     process, including a trailing `NULL` pointer as in the specification for
///     the POSIX `environ` variable. The array and the strings in it must
///     remain valid for the lifetime of the process, and the caller is not
///     responsible for deallocating them.
///
/// - Returns: Whether or not `*outEnvironment` was successfully initialized. If
///   the function returns `false`, the value of `*outEnvironment` is undefined
///   and the testing library assumes no environment variables exist in the
///   current process. If the function returns `true`, but `*outEnvironment` is
///   `NULL`, the testing library acts as if this function returned `false`.
///
/// The testing library uses this function to configure the current process
/// before running any tests. For more information about environment variables
/// that the testing library uses, review `EnvironmentVariables.md` in this
/// repository's `Documentation` folder.
///
/// ### Default implementation
///
/// The default implementation returns `false`, indicating no environment block
/// is available.
///
/// ### Reference implementations
///
/// An implementation that has access to the environment variables set in the
/// current process can provide them via this function:
///
/// ```c
/// extern char **environ;
///
/// bool _swift_testing_getEnvironment(char ***outEnvironment) {
///   *outEnvironment = environ;
///   return true;
/// }
/// ```
///
/// If your platform does not support environment variables, or you cannot get
/// them at runtime, your implementation can return `false`:
///
/// ```c
/// bool _swift_testing_getEnvironment(char ***outEnvironment) {
///   return false;
/// }
/// ```
///
/// ### Concurrency support
///
/// The testing library calls this function at most once during the lifetime of
/// a test process. General thread safety issues with the POSIX `environ`
/// variable are [well-documented](https://www.austingroupbugs.net/view.php?id=188)
/// and are beyond the Platform Abstraction Layer's purview.
SWIFT_TESTING_EXTERN SWIFT_TESTING_NODISCARD bool _swift_testing_getEnvironment(char *SWIFT_TESTING_NULLABLE *SWIFT_TESTING_NULLABLE *SWIFT_TESTING_NONNULL outEnvironment);

// MARK: - System metadata

/// Get information about the embedded system on which (or for which) Swift
/// Testing has been built and is running.
///
/// - Parameters:
///   - outEmbeddedTargetInfo: A pointer to memory large enough to hold a C
///     string. On return, initialized to a UTF-8-encoded C string representing
///     some human-readable information identifying the current system. The
///     string must remain valid for the lifetime of the process, and the caller
///     is not responsible for deallocating it.
///
/// - Returns: Whether or not `*outEmbeddedTargetInfo` was successfully
///   initialized. If the function returns `false`, the value of
///   `*outEmbeddedTargetInfo` is undefined and the testing library assumes
///   there is no human-readable information available about the system. If the
///   function returns `true`, but `*outEmbeddedTargetInfo` is `NULL`, the
///   testing library acts as if this function returned `false`.
///
/// The testing library uses this function to describe the embedded system it
/// is running on. This information is used for diagnostic purposes only.
///
/// An implementation may choose to return a constant string, a string stored in
/// statically-allocated memory, or a string allocated at runtime. The resulting
/// string's meaning is implementation-defined, but where possible should
/// include useful information about the system's hardware, software, or other
/// defining characteristics.
///
/// ### Default implementation
///
/// The default implementation returns `false`, indicating no platform-specific
/// information is available.
///
/// ### Reference implementations
///
/// On POSIX-compliant targets, this function can be implemented as a call to
/// `uname()`:
///
/// ```c
/// bool _swift_testing_getEmbeddedTargetInfo(const char **outEmbeddedTargetInfo) {
///   static char *result = NULL;
///
///   if (!result) {
///     struct utsname name {};
///     if (0 == uname(&name)) {
///       (void)asprintf(&result, "%s (%s)", name.release, name.version);
///     }
///   }
///
///   *outEmbeddedTargetInfo = result;
///   return (result != NULL);
/// }
/// ```
///
/// If no meaningful information about the system is available, your
/// implementation can return `false`:
///
/// ```c
/// bool _swift_testing_getEmbeddedTargetInfo(const char **outEmbeddedTargetInfo) {
///   return false;
/// }
/// ```
///
/// ### Concurrency support
///
/// The testing library calls this function at most once during the lifetime of
/// a test process.
SWIFT_TESTING_EXTERN SWIFT_TESTING_NODISCARD bool _swift_testing_getEmbeddedTargetInfo(const char *SWIFT_TESTING_NULLABLE *SWIFT_TESTING_NONNULL outEmbeddedTargetInfo);

// MARK: - Console output

/// A type describing the capabilities of the current system's console output.
typedef struct swift_testing_console_capabilities_t {
  /// Whether or not the testing library should add ANSI escape codes to its
  /// console output.
  ///
  /// ## See Also
  ///
  /// - ``Event/ConsoleOutputRecorder/Options/useANSIEscapeCodes``
  unsigned int useANSIEscapeCodes : 1;

  /// The bit depth of ANSI colors supported by the current system's console.
  ///
  /// For example, black-and-white output has a bit depth of `1`, and true color
  /// output has a bit depth of `24`. Values of `1`, `4`, `8`, and `24` are
  /// supported. `0` is treated as equivalent to `1`, while all other values are
  /// rounded down to the nearest supported value.
  ///
  /// ## See Also
  ///
  /// - ``Event/ConsoleOutputRecorder/Options/ansiColorBitDepth``
  unsigned int ansiColorBitDepth : 5;
} swift_testing_console_capabilities_t SWIFT_TESTING_SENDABLE;

/// Get the capabilities of the current system's console output.
///
/// - Parameters:
///   - outConsoleCapabilities: A pointer to memory large enough to hold an
///     instance of the ``swift_testing_console_capabilities_t`` structure. On
///     return, initialized to an instance of that type that describes the
///     capabilities of the console `_swift_testing_writeToConsole()` writes to.
///
/// - Returns: Whether or not `*outConsoleCapabilities` was successfully
///   initialized. If the function returns `false`, the value of
///   `*outConsoleCapabilities` is undefined and the testing library assumes the
///   system console has none of the enumerated capabilities.
///
/// The testing library uses this function to determine what, if any,
/// capabilities the system console has.
///
/// - Important: The testing library may add additional fields to the
///   ``swift_testing_console_capabilities_t`` structure in the future. To
///   ensure source compatibility if the structure changes, be sure to
///   initialize the entire structure:
///
///   ```c
///   swift_testing_console_capabilities_t good = {};
///   swift_testing_console_capabilities_t bad;
///   ```
///
/// ### Default implementation
///
/// The default implementation returns `false`, indicating the current system's
/// console has none of the enumerated capabilities.
///
/// ### Reference implementations
///
/// If you write console output to `stderr` and the system supports the POSIX
/// [`isatty()`](https://pubs.opengroup.org/onlinepubs/9799919799/functions/isatty.html)
/// function, you could implement this function as follows to enable 16-color
/// output:
///
/// ```c
/// bool _swift_testing_getConsoleCapabilities(swift_testing_console_capabilities_t *outConsoleCapabilities) {
///   if (isatty(STDERR_FILENO)) {
///     const char *term = getenv("TERM");
///     if (term && 0 != strcmp(term, "dumb")) {
///       outConsoleCapabilities->useANSIEscapeCodes = true;
///       outConsoleCapabilities->ansiColorBitDepth = 4;
///       return true;
///     }
///   }
///   return false;
/// }
/// ```
///
/// This function can be implemented to simply return `false` if the current
/// system's console has none of the enumerated capabilities:
///
/// ```c
/// bool _swift_testing_getConsoleCapabilities(swift_testing_console_capabilities_t *outConsoleCapabilities) {
///   return false;
/// }
/// ```
///
/// ### Concurrency support
///
/// This function's implementation must be concurrency-safe unless the system is
/// single-threaded.
SWIFT_TESTING_EXTERN SWIFT_TESTING_NODISCARD bool _swift_testing_getConsoleCapabilities(swift_testing_console_capabilities_t *SWIFT_TESTING_NONNULL outConsoleCapabilities);

/// Writes a sequence of UTF-8 code points to the current system's console.
///
/// - Parameters:
///   - chars: The UTF-8 code points to write. It is not `NULL`-terminated.
///   - count: The number of UTF-8 code points at `chars`.
///
/// The testing library uses this function to write a _human-readable_
/// transcript of a test run. If possible, the implementation should write
/// output to the standard error stream. Calls to the Swift standard library's
/// `print()` function (or similar interfaces) do not use this function.
///
/// - Important: If the `_swift_testing_getConsoleCapabilities()` function
///   returns `true` and configures any of the supported capabilities, then
///   `chars` may contain ANSI escape codes or other metacontent in addition to
///   human-readable text. If the current system's console only supports plain
///   text, make sure your implementation of that function returns `false`.
///
/// ### Default implementation
///
/// The testing library does not provide a default implementation of this
/// function.
///
/// ### Reference implementations
///
/// This function can be implemented as a call to `fwrite()`:
///
/// ```c
/// void _swift_testing_writeToConsole(const uint8_t *chars, size_t count) {
///   fwrite(chars, 1, count, stderr);
/// }
/// ```
///
/// If you want to redirect output from the testing library to the same place
/// that the standard library directs output from `print()`, you can call
/// `_swift_writeToStandardOutput()`:
///
/// ```c
/// extern void _swift_writeToStandardOutput(const unsigned char *, size_t);
///
/// void _swift_testing_writeToConsole(const uint8_t *chars, size_t count) {
///   _swift_writeToStandardOutput(chars, count);
/// }
/// ```
///
/// If your platform does not support any form of human-readable console output,
/// you can implement this function as a no-op.
///
/// ### Concurrency support
///
/// This function's implementation must be concurrency-safe unless the system is
/// single-threaded.
SWIFT_TESTING_EXTERN void _swift_testing_writeToConsole(const uint8_t *SWIFT_TESTING_NONNULL chars, size_t count);

// MARK: - JSON output

/// Writes a JSON object.
///
/// - Parameters:
///   - path: A C string representing the destination to write JSON to. This
///     string is user-supplied and is not validated by the testing library.
///   - json: The JSON bytes to write. It is not `NULL`-terminated.
///   - count: The number of bytes at `json`.
///   - terminator: If not `NULL`, a pointer to a single byte to write
///     immediately after writing `json`. This byte is not included in `json` to
///     avoid creating unnecessary copies of `json` in memory.
///
/// The testing library uses this function to write the JSON event stream to the
/// destination described by the `path` argument.
///
/// On systems with full file I/O support, `path` could be a file system path
/// where the implementation should open a file for writing. It may also be a
/// string representation of some other destination (for example, the virtual
/// address of a hardware register) if appropriate to the platform. Ultimately,
/// the semantic meaning of this string is unspecified by the testing library.
///
/// ### Default implementation
///
/// The default implementation returns `false`, indicating the current system
/// does not handle the JSON event stream.
///
/// ### Reference implementations
///
/// If your system supports file I/O and the C file API, you could implement
/// this function with the following algorithm in C:
///
/// ```c
/// static FILE *getOrCreateCachedFILE(const char *path) {
///   FILE *result = NULL;
///   lockCache(); {
///     result = /* ... */;
///   } unlockCache();
///   return result;
/// }
///
/// void _swift_testing_writeJSON(const char *path, const uint8_t *json, size_t count, const uint8_t terminator[1]) {
///   FILE *f = getOrCreateCachedFILE(path);
///   if (f) {
///     flockfile(f); {
///       fwrite(json, 1, count, f);
///       if (terminator) {
///         fputc(*terminator, f);
///       }
///     } funlockfile(f);
///   }
/// }
/// ```
///
/// If your platform does not support writing JSON or consuming it later, you
/// can implement this function as a no-op.
///
/// ### Concurrency support
///
/// This function's implementation must be concurrency-safe unless the system is
/// single-threaded. The testing library may pass more than one path over time.
/// In the reference example above, you can substitute platform-specific
/// equivalents for `flockfile()` and `funlockfile()` if needed, or omit them
/// entirely in single-threaded environments.
SWIFT_TESTING_EXTERN void _swift_testing_writeJSON(const char *SWIFT_TESTING_NONNULL path, const uint8_t *SWIFT_TESTING_NONNULL json, size_t count, const uint8_t terminator[SWIFT_TESTING_NULLABLE 1]);

// MARK: - Test timing

/// A type representing a duration since some epoch.
typedef struct swift_testing_duration_t {
  /// The number of whole seconds since the epoch.
  uint32_t seconds;

  /// The number of nanoseconds, not counting whole seconds, since the epoch.
  ///
  /// The value of this field should be less than `1000000000`.
  uint32_t nanoseconds : 30;
} swift_testing_duration_t SWIFT_TESTING_SENDABLE;

/// Get the amount of time that has passed since the system's epoch.
///
/// - Parameters:
///   - outDuration: On successful return, set to the amount of time that has
///     passed since the system's epoch.
///
/// - Returns: Whether or not `*outDuration` was successfully initialized. If
///   the function returns `false`, the value of `*outDuration` is undefined and
///   the testing library assumes a time of `0`.
///
/// The testing library uses this function to determine how long tests take to
/// run.
///
/// The system's epoch is typically the time when it booted or the time the
/// current process started. Avoid using the UNIX epoch (1970-01-01 00:00:00 UT)
/// or another realtime (wall-clock) epoch as the realtime clock can be adjusted
/// at runtime and may unexpectedly decrease. The epoch time itself does not
/// need to be representable in Swift.
///
/// The result of this function should have at least millisecond resolution. If
/// the platform does not support millisecond resolution or finer, the
/// implementation should still be as precise as possible. If the platform only
/// supports one-second resolution or coarser, the implementation must set
/// `outDuration->nanoseconds` to `0` before successfully returning.
///
/// - Note: Where possible, the implementation should use a suspending clock
///   rather than a continuous clock (that is, time the system spends asleep
///   should not, ideally, count toward the result of this function).
///
/// ### Default implementation
///
/// The default implementation of this function calls the core Platform
/// Abstraction Layer function `_swift_clockSuspending_getTime()`.
///
/// ### Reference implementations
///
/// On systems with the POSIX `clock_gettime()`, this function can be
/// implemented with the following algorithm:
///
/// ```c
/// bool _swift_testing_getDurationSinceSystemEpoch(swift_testing_duration_t *outDuration) {
///   struct timespec ts = {};
///   if (0 != clock_gettime(CLOCK_MONOTONIC, &ts)) {
///     return false;
///   }
///   outDuration->seconds = (uint32_t)ts.tv_sec;
///   outDuration->nanoseconds = (uint32_t)ts.tv_nsec;
///   return true;
/// }
/// ```
///
/// - Note: POSIX-compliant systems implement a variety of different clocks, and
///   they do not all implement `CLOCK_MONOTONIC`. Consult your platform's
///   documentation to determine the correct clock constant to pass to
///   `clock_gettime()`.
///
/// The implementation can also use system-specific interfaces to compute the
/// current time. For example, if the target is an Arduino board, you could use
/// the [`millis()`](https://docs.arduino.cc/language-reference/en/functions/time/millis/)
/// function:
///
/// ```c
/// bool _swift_testing_getDurationSinceSystemEpoch(swift_testing_duration_t *outDuration) {
///   unsigned long ms = millis();
///   outDuration->seconds = ms / 1000;
///   outDuration->nanoseconds = (ms % 1000) * 1000000; // ns per ms
///   return true;
/// }
/// ```
///
/// If the platform does not provide any high-level interfaces for computing the
/// current time, it may still provide lower-level interfaces for querying the
/// system counter, which can then be divided by the CPU's frequency to get an
/// approximate time value. The implementation of this logic is left as an
/// exercise for the reader.
///
/// This function can be implemented to simply return `false` if the platform
/// has no way to get the current time:
///
/// ```c
/// bool _swift_testing_getDurationSinceSystemEpoch(swift_testing_duration_t *outDuration) {
///   return false;
/// }
/// ```
///
/// ### Concurrency support
///
/// This function's implementation must be concurrency-safe unless the system is
/// single-threaded.
SWIFT_TESTING_EXTERN SWIFT_TESTING_NODISCARD bool _swift_testing_getDurationSinceSystemEpoch(swift_testing_duration_t *SWIFT_TESTING_NONNULL outDuration);

// MARK: - Process lifetime

/// Perform any actions that need to be performed regularly, but which may be
/// blocked by a test run.
///
/// The testing library uses this function to ensure that any time-sensitive,
/// platform-specific operations have a chance to run.
///
/// During a test run, the testing library calls this function whenever the
/// testing library posts an event. At a minimum, events occur every time a test
/// suite, test function, or test case starts and ends, as well as every time a
/// test records an issue or attachment.
///
/// If your implementation of this function causes the testing library to post
/// an event, the testing library does not call back into this function unless
/// that event is posted from another task.
///
/// - Important: This function is not guaranteed to be called at a specific time
///   interval. A long-running test function that never records an issue or
///   attachment may not post any events until it completes.
///
/// ### Default implementation
///
/// The default implementation of this function does nothing.
///
/// ### Reference implementations
///
/// On systems with external event or message queues, you can use this function
/// to ensure that they are serviced periodically. For example, if your test
/// process uses Core Foundation and schedules work on the main run loop, you
/// can implement this function to call `CFRunLoopRunInMode()`:
///
/// ```c
/// void _swift_testing_heartbeat(void) {
///   if (pthread_main_np()) {
///     (void)CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.0, true);
///   }
/// }
/// ```
///
/// See the documentation for ``swift_testing_embeddedCancel()`` for a reference
/// implementation of this function that cancels a test run when the user
/// presses Ctrl+C.
///
/// ### Concurrency support
///
/// This function's implementation must be concurrency-safe unless the system is
/// single-threaded.
///
/// ## See Also
///
/// - ``swift_testing_embeddedCancel()``
SWIFT_TESTING_EXTERN void _swift_testing_heartbeat(void);

/// Exit the current process.
///
/// - Parameters:
///   - exitCode: An exit code to pass back to the system.
///
/// The testing library calls this function when `swift_testing_embeddedMain()`
/// finishes running tests.
///
/// - Important: The testing library does _not_ call this function when
///   `swift_testing_embeddedMainWithCompletionHandler()` finishes; if you run
///   tests using that function, you are responsible for handling process
///   termination in the completion handler.
///
/// ### Default implementation
///
/// The default implementation of this function calls the core Platform
/// Abstraction Layer function `_swift_exit()`.
///
/// ### Concurrency support
///
/// The testing library calls this function at most once during the lifetime of
/// a test process.
SWIFT_TESTING_EXTERN SWIFT_TESTING_NORETURN void _swift_testing_exit(int exitCode);
#endif
