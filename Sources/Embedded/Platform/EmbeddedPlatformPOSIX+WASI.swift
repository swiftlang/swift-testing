//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

internal import _TestingInternals

#if hasFeature(Embedded)
@c @implementation func _swift_testing_writeToConsole(_ chars: UnsafePointer<UInt8>, _ count: Int) {
  unsafe write(STDERR_FILENO, chars, count)
}

#if !SWT_NO_ABI_JSON_SCHEMA
@c @implementation func _swift_testing_writeJSON(_ path: UnsafePointer<CChar>, _ json: UnsafePointer<UInt8>, _ count: Int, _ terminator: UnsafePointer<UInt8>?) {
  // To avoid maintaining a mapping of paths to files, this implementation only
  // supports writing to the /dev/fd/ virtual filesystem.
  var fd: CInt = -1
  if unsafe 0 == strcmp(path, "/dev/stdout") {
    fd = STDOUT_FILENO
  } else if unsafe 0 == strcmp(path, "/dev/stderr") {
    fd = STDERR_FILENO
  } else {
    // See if it looks like a path in the file descriptor virtual file system.
    let slashDevFD = "/dev/fd/"
    if unsafe 0 == strncmp(path, slashDevFD, strlen(slashDevFD)) {
      var end: UnsafeMutablePointer<CChar>?
      let longFD = unsafe strtol(path + strlen(slashDevFD), &end, 10)
      guard unsafe end?.pointee == 0 else {
        return
      }
      fd = CInt(exactly: longFD) ?? -1
    }
  }
  guard fd >= 0 else {
    return
  }

  if let terminator = unsafe terminator {
    unsafe withTemporaryAllocation(of: iovec.self, capacity: 2) { vecs in
      unsafe vecs.append(iovec(iov_base: UnsafeMutableRawPointer(mutating: json), iov_len: count))
      unsafe vecs.append(iovec(iov_base: UnsafeMutableRawPointer(mutating: terminator), iov_len: 1))
      unsafe vecs.span.withUnsafeBufferPointer { vecs in
        _ = unsafe writev(fd, vecs.baseAddress!, 2)
      }
    }
  } else {
    unsafe write(fd, json, count)
  }
}
#endif
#endif
