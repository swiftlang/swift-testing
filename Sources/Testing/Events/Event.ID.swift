//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for Swift project authors
//

#if canImport(Synchronization)
private import Synchronization
#endif

@available(_uint128API, *)
extension Event: Identifiable {
  /// This event's unique identifier.
  ///
  /// An event's ID defines the order in which it was created relative to other
  /// events in the same process. No ordering is defined for events created in
  /// separate processes or across different versions of the testing library.
  public internal(set) var id: ID {
    get {
#if os(anyAppleOS)
      _id as! ID
#else
      _id
#endif
    }
    set {
      _id = newValue
    }
  }

  public struct ID: Sendable, Equatable, Hashable, Comparable {
    init(_ uuid: UInt128) {
      rawValue = uuid
    }

    /// The raw bits of the underlying UUID.
    fileprivate var rawValue: UInt128

    public static func <(lhs: Self, rhs: Self) -> Bool {
      lhs.rawValue < rhs.rawValue
    }
  }
}

@available(_uint128API, *)
extension Event.ID {
  /// A mask this process will apply to all generated UUIDs.
  ///
  /// This value masks the entire `"custom_a"` and `"custom_b"` fields of a v8
  /// UUID as well as the high 30 bits of the `"custom_c"` field. The remaining
  /// 32 bits of the `"custom_c"` field are used by `_nextLow32BitValue`.
  ///
  /// This value is derived from the system clock, if available, and is randomly
  /// generated otherwise. By using the system clock, we ensure that events in a
  /// later process are ordered higher than those in an earlier one (though we
  /// cannot guarantee it in all contexts or if the clock wraps around).
  ///
  /// This value also pre-sets the standard v8 UUID `"version"` and `"variant"`
  /// fields.
  private static let _processMask: UInt128 = {
    let instant = Test.Clock.Instant.now
    let timeValue: TimeValue?
#if !hasFeature(Embedded)
#if !SWT_NO_SUSPENDING_CLOCK
    timeValue = instant.suspending
#elseif !SWT_NO_UTC_CLOCK
    timeValue = instant.wall
#else
    timeValue = nil
#endif
#else
    timeValue = instant.sinceSystemEpoch
#endif

    var result: UInt128
    if let timeValue, timeValue.rawValue > .zero {
      let nanoseconds = timeValue.rawValue.attoseconds / 1_000_000_000
      result = UInt128(bitPattern: nanoseconds)
    } else {
      // There was no system clock available, so use a random number. The
      // "custom_a" field is 48 bits wide.
      result = .random(in: 0 ... .max)
    }

    // Shift the bits around to construct the mask. Start with the initial fixed
    // "version" and "variant" bits.
    var mask: UInt128 = 0x00000000_00008000_80000000_00000000

    // Fill the "custom_a" field (48 high bits).
    mask |= (result & 0x00000000_03FFFFFF_FFFFFC00_00000000) << 38

    // Fill the "custom_b" field (12 middle bits).
    mask |= (result & 0x00000000_00000000_000003FF_C0000000) << 34

    // Fill the top 30 bits of the "custom_c" field, leaving 32 bits for the
    // monotonically increasing value.
    mask |= (result & 0x00000000_00000000_00000000_3FFFFFFF) << 32

    return mask
  }()

  /// A monotonically increasing value we use to populate the low 32 bits of the
  /// UUIDs we generate.
  ///
  /// This type assumes that `CInt` is 32 bits wide; if it is not, it may be
  /// truncated or zero-extended as needed.
  private static let _nextLow32BitValue = Atomic<CInt>(0)

  /// Get the next available event ID in the current process.
  ///
  /// - Returns: The next available event ID.
  static func next() -> Self {
    // Construct a v8 UUID containing the event's ID. For more information about
    // v8 UUIDs, see RFC 9562.

    // Start with the process-wide mask computed from the system clock and add
    // the next monotonically increasing value to it.
    let lowValue = _nextLow32BitValue.add(1, ordering: .sequentiallyConsistent).oldValue
    let low32BitValue = UInt32(truncatingIfNeeded: CUnsignedInt(bitPattern: lowValue))
    let uuid = _processMask | UInt128(low32BitValue)

    return Self(uuid)
  }
}

// MARK: - CustomStringConvertible

@available(_uint128API, *)
extension Event.ID: CustomStringConvertible {
  public var description: String {
    // Construct a string representation of the UUID of the usual form.
    return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 8 + 4 + 4 + 4 + 12 + 4 + 1) { buffer in
      let baseAddress = buffer.baseAddress!

      buffer.initialize(repeating: UInt8(ascii: "-"))
      buffer[buffer.count - 1] = 0

      withUnsafePointer(to: rawValue.bigEndian) { uuid in
        uuid.withMemoryRebound(to: UInt16.self, capacity: 8) { words in
          func storeWord(_ index: Int, segment: Int) {
            let word = UInt16(bigEndian: words[index])
            word.storeASCIIHexadecimalValue(to: baseAddress + (index * 4) + segment)
          }
          storeWord(0, segment: 0)
          storeWord(1, segment: 0)
          storeWord(2, segment: 1)
          storeWord(3, segment: 2)
          storeWord(4, segment: 3)
          storeWord(5, segment: 4)
          storeWord(6, segment: 4)
          storeWord(7, segment: 4)
        }
      }

      return String(cString: baseAddress)
    }
  }
}
