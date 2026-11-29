//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

extension Numeric where Self: CustomStringConvertible {
  /// Form an English noun phrase describing this number of values.
  ///
  /// - Parameters:
  ///   - noun: A singular noun describing the kind of values being counted,
  ///     such as `"issue"` or `"test"`.
  ///
  /// - Returns: An English-language string composed of `self` and `noun`, with
  ///   `noun` being pluralized if `self` does not equal `1`. For example,
  ///   `5.counting("duck")` produces `"5 ducks"`.
  func counting(_ noun: String) -> String {
    if self == 1 {
      return "1 \(noun)"
    }
    return "\(self) \(noun)s"
  }
}

// MARK: -

extension UInt8 {
  /// Whether or not this instance is an ASCII newline character (`\n` or `\r`).
  var isASCIINewline: Bool {
    self == UInt8(ascii: "\r") || self == .asciiNewlineCharacter
  }

  /// The canonical ASCII newline character, `"\n"`.
  @inline(always) static var asciiNewlineCharacter: Self {
    UInt8(ascii: "\n")
  }
}

// MARK: -

extension FixedWidthInteger where Self: UnsignedInteger {
  /// Get the hexadecimal representation of this number as an ASCII string.
  ///
  /// - Parameters:
  ///   - body: A function to invoke. A buffer containing the ASCII hexadecimal
  ///     representation of `self` is passed to this function. For example, if
  ///     `self` is 16 bits wide and equals `123` (`0x7B`), the buffer contains
  ///     `["0", "0", "7", "B"]`. The buffer does not include a `"0x"` prefix
  ///     and is not NUL-terminated.
  ///
  /// - Returns: Whatever is returned by `body`.
  func withASCIIHexadecimalRepresentation<R>(_ body: (UnsafeBufferPointer<UInt8>) -> R) -> R {
    let byteCount = Self.bitWidth / UInt8.bitWidth
    return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: byteCount * 2) { buffer in
      let baseAddress = buffer.baseAddress!

      func appendNybble(_ nybble: UInt8, to address: UnsafeMutablePointer<UInt8>) {
        if nybble < 0xA {
          address.pointee = UInt8(ascii: "0") + nybble
        } else {
          address.pointee = UInt8(ascii: "A") + (nybble - 0xA)
        }
      }

      withUnsafeBytes(of: self.bigEndian) { bytes in
        for i in 0 ..< byteCount {
          appendNybble((bytes[i] & 0xF0) >> 4, to: baseAddress + (i * 2))
          appendNybble((bytes[i] & 0x0F) >> 0, to: baseAddress + (i * 2) + 1)
        }
      }
      return body(.init(buffer))
    }
  }
}
