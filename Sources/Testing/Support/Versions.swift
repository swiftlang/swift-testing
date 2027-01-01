//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

private import _TestingInternals
private import SwiftShims

#if !hasFeature(Embedded)
/// A human-readable string describing the current operating system's version.
///
/// This value's format is platform-specific and is not meant to be
/// machine-readable. It is added to the output of a test run when using
/// an event writer.
///
/// This value is not part of the public interface of the testing library.
let operatingSystemVersion: String = {
#if !SWT_NO_SYSCTL && os(anyAppleOS) && false
  let productVersion = unsafe sysctlbyname("kern.osproductversion", as: String.self) ?? ""
  let buildNumber = unsafe sysctlbyname("kern.osversion", as: String.self) ?? ""
  switch (productVersion, buildNumber) {
  case ("", ""):
    break
  case let ("", buildNumber):
    return buildNumber
  case let (productVersion, ""):
    return productVersion
  default:
    return "\(productVersion) (\(buildNumber))"
  }
#elseif !SWT_NO_UNAME && (os(anyAppleOS) || os(Linux) || os(FreeBSD) || os(OpenBSD))
  var name = utsname()
  if unsafe 0 == uname(&name) {
    let release = withUnsafeBytes(of: name.release) { release in
      String(validatingCString: Span(viewing: unsafe release.bytes)) ?? ""
    }
    let version = withUnsafeBytes(of: name.version) { version in
      String(validatingCString: Span(viewing: unsafe version.bytes)) ?? ""
    }
    switch (release, version) {
    case ("", ""):
      break
    case let (release, ""):
      return release
    case let ("", version):
      return version
    default:
      return "\(release) (\(version))"
    }
  }
#elseif os(Android)
  if let version = systemProperty(named: "ro.build.version.release") {
    return "Android \(version)"
  }
#elseif os(Windows)
  // See if we can query the kernel directly, bypassing the fake-out logic added
  // in Windows 10 and later that misreports the OS version. GetVersionExW()
  // basically always lies on Windows 10, so don't bother calling it on a
  // fallback path.
  let RtlGetVersion = unsafe symbol(in: GetModuleHandleA("ntdll.dll"), named: "RtlGetVersion").map {
    unsafe castCFunction(at: $0, to: (@convention(c) (UnsafeMutablePointer<OSVERSIONINFOW>) -> NTSTATUS).self)
  }
  if let RtlGetVersion = unsafe RtlGetVersion {
    var versionInfo = OSVERSIONINFOW()
    versionInfo.dwOSVersionInfoSize = .init(MemoryLayout.stride(ofValue: versionInfo))
    if unsafe RtlGetVersion(&versionInfo) >= 0 {
      var result = "\(versionInfo.dwMajorVersion).\(versionInfo.dwMinorVersion) Build \(versionInfo.dwBuildNumber)"

      // Include Service Pack details if available.
      if versionInfo.szCSDVersion.0 != 0 {
        withUnsafeBytes(of: versionInfo.szCSDVersion) { szCSDVersion in
          unsafe szCSDVersion.withMemoryRebound(to: CWideChar.self) { szCSDVersion in
            if let szCSDVersion = unsafe String.decodeCString(szCSDVersion.baseAddress!, as: UTF16.self)?.result {
              result += " (\(szCSDVersion))"
            }
          }
        }
      }

      return result
    }
  }
#elseif os(WASI)
  // WASI does not have an API to get the current WASI or Wasm version.
  // wasi-libc does have uname(3), but it's stubbed out.
#else
#warning("Platform-specific implementation missing: OS version unavailable")
#endif
  return "unknown"
}()

#if targetEnvironment(simulator)
/// A human-readable string describing the simulated operating system's version.
///
/// This value's format is platform-specific and is not meant to be
/// machine-readable. It is added to the output of a test run when using
/// an event writer.
///
/// This value is not part of the public interface of the testing library.
let simulatorVersion: String = {
  let productVersion = Environment.variable(named: "SIMULATOR_RUNTIME_VERSION") ?? ""
  let buildNumber = Environment.variable(named: "SIMULATOR_RUNTIME_BUILD_VERSION") ?? ""
  switch (productVersion, buildNumber) {
  case ("", ""):
    return "unknown"
  case let ("", buildNumber):
    return buildNumber
  case let (productVersion, ""):
    return productVersion
  default:
    return "\(productVersion) (\(buildNumber))"
  }
}()
#endif
#else
/// A human-readable C string describing the current Embedded Swift target.
///
/// We keep a reference directly to the C string in order to avoid an apparent
/// memory leak if the implementation heap-allocates it.
///
/// For more information, see ``embeddedTargetInfo``.
private nonisolated(unsafe) let _embeddedTargetInfoCString: UnsafePointer<CChar>? = {
  var result: UnsafePointer<CChar>?
  guard unsafe _swift_testing_getEmbeddedTargetInfo(&result) else {
    return nil
  }
  return unsafe result
}()

/// A human-readable string describing the current Embedded Swift target.
///
/// This value's format is platform-specific and is not meant to be
/// machine-readable. It is added to the output of a test run when using
/// an event writer.
///
/// This value is not part of the public interface of the testing library.
var embeddedTargetInfo: String? {
  unsafe _embeddedTargetInfoCString.flatMap(String.init(validatingCString:))
}
#endif

#if os(Android)
/// A human-readable string describing the current device's supported Android
/// API level.
///
/// This value's format is platform-specific and is not meant to be
/// machine-readable. It is added to the output of a test run when using
/// an event writer.
///
/// This value is not part of the public interface of the testing library.
let apiLevel: String = {
  systemProperty(named: "ro.build.version.sdk") ?? "unknown"
}()
#endif

/// A human-readable string describing the testing library's version.
///
/// This value's format is platform-specific and is not meant to be
/// machine-readable. It is added to the output of a test run when using
/// an event writer.
///
/// This value is not part of the public interface of the testing library.
let testingLibraryVersion: String = {
  var result = unsafe swt_getTestingLibraryVersion().flatMap(String.init(validatingCString:)) ?? "unknown"

  // Get details of the git commit used when compiling the testing library.
  var commitHash: UnsafePointer<CChar>?
  var commitModified = CBool(false)
  unsafe swt_getTestingLibraryCommit(&commitHash, &commitModified)

  if let commitHash = unsafe commitHash.flatMap(String.init(validatingCString:)) {
    // Truncate to 15 characters of the hash to match `swift --version`.
    let commitHash = commitHash.prefix(15)
    if commitModified {
      result = "\(result) (\(commitHash) - modified)"
    } else {
      result = "\(result) (\(commitHash))"
    }
  }

  return result
}()

/// Get the LLVM target triple used to build the testing library, if available.
///
/// This value is not part of the public interface of the testing library.
var targetTriple: String? {
  unsafe swt_getTargetTriple().flatMap(String.init(validatingCString:))
}

/// A human-readable string describing the Swift Standard Library's version.
///
/// This value is not part of the public interface of the testing library.
let swiftStandardLibraryVersion: VersionNumber? = {
  let packedValue = _SwiftStdlibVersion.current._value
  return VersionNumber(
    majorComponent: .init((packedValue & 0xFFFF0000) >> 16),
    minorComponent: .init((packedValue & 0x0000FF00) >> 8),
    patchComponent: .init((packedValue & 0x000000FF) >> 0)
  )
}()

/// The version of the Swift compiler used to build the testing library.
///
/// This value is determined at compile time by the Swift compiler. For more
/// information, see [Version.h](https://github.com/swiftlang/swift/blob/main/include/swift/Basic/Version.h)
/// and [ClangImporter.cpp](https://github.com/swiftlang/swift/blob/main/lib/ClangImporter/ClangImporter.cpp)
/// in the Swift repository.
///
/// This value is not part of the public interface of the testing library.
var swiftCompilerVersion: VersionNumber {
  let packedValue = swt_getSwiftCompilerVersion()
  if packedValue == 0, let swiftStandardLibraryVersion {
    // The compiler did not supply its version. This is currently expected on
    // non-Darwin targets in particular. Substitute the stdlib version (which
    // should generally be aligned on non-Darwin targets.)
    return swiftStandardLibraryVersion
  }
  return VersionNumber(
    majorComponent: .init((packedValue % 1_000_000_000_000_000) / 1_000_000_000_000),
    minorComponent: .init((packedValue % 1_000_000_000_000)     / 1_000_000_000),
    patchComponent: .init((packedValue % 1_000_000_000)         / 1_000_000)
  )
}

/// The (runtime, not compile-time) version of glibc in use on this system.
///
/// This value is not part of the public interface of the testing library.
let glibcVersion: VersionNumber? = {
  var major = CInt(0)
  var minor = CInt(0)
  guard unsafe swt_getGNUCLibraryVersion(&major, &minor) else {
    return nil
  }
  return VersionNumber(majorComponent: .init(clamping: major), minorComponent: .init(clamping: minor))
}()

// MARK: - sysctlbyname() Wrapper

#if !hasFeature(Embedded) && !SWT_NO_SYSCTL && os(anyAppleOS)
/// Get a string value by calling `sysctlbyname()`.
///
/// - Parameters:
///   - name: The name of the value to get, such as `"kern.osversion"`.
///
/// - Returns: A string containing the requested value interpreted as a UTF-8
///   string, or `nil` if the value could not be read or could not be
///   interpreted as UTF-8.
///
/// This function is not part of the public interface of the testing library.
@unsafe
func sysctlbyname(_ name: String, as _: String.Type) -> String? {
  name.withCString { name in
    var szValue = 0
    if unsafe 0 == sysctlbyname(name, nil, &szValue, nil, 0) {
      return withTemporaryAllocation(of: CChar.self, capacity: szValue) { output -> String? in
        let result = unsafe output.withUnsafeMutableBufferPointer { buffer, initializedCount in
          let result = unsafe sysctlbyname(name, buffer.baseAddress!, &szValue, nil, 0)
          if result == 0 {
            initializedCount = szValue
          }
          return result
        }
        guard result == 0 else {
          return nil
        }
        return String(validatingCString: output.span)
      }
    }
    return nil
  }
}
#endif

#if os(Android)
/// Get the Android system property with the given name.
///
/// - Parameters:
///   - name: The name of the system property to get.
///
/// - Returns: The value of the requested system property, or `nil` if it could
///   not be read or could not be converted to a string.
func systemProperty(named name: String) -> String? {
  withTemporaryAllocation(of: CChar.self, capacity: Int(PROP_VALUE_MAX)) { output in
    unsafe output.withUnsafeMutableBufferPointer { buffer, initializedCount in
      initializedCount = Int(clamping: unsafe __system_property_get(name, buffer.baseAddress!)) + 1
    }
    if output.count > 1 {
      return unsafe String(validatingCString: output.span)
    }
    return nil
  }
}
#endif
