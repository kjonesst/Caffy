import Foundation

/// A hash that gives the same number for the same text on every device and
/// every launch.
///
/// Swift's `hashValue` is randomly seeded each time the app starts, so it must
/// never decide anything the user can see. Anything chosen "at random but
/// always the same" (a title's wording, a fallback palette) uses this instead.
nonisolated enum StableHash {
    /// The 64-bit FNV-1a hash of `text`'s UTF-8 bytes.
    static func fnv1a64(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            // `&*=` multiplies and wraps around on overflow, as FNV expects.
            hash &*= 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// An index in `0..<count`, always the same for the same `key`.
    static func index(for key: String, count: Int) -> Int {
        precondition(count > 0, "Can't pick from an empty list")
        return Int(fnv1a64(key) % UInt64(count))
    }
}

/// Builds up one `StableHash`-style number from many values, in order.
nonisolated struct StableHasher {
    private(set) var value: UInt64 = 0xcbf2_9ce4_8422_2325

    private mutating func add(_ byte: UInt8) {
        value ^= UInt64(byte)
        value &*= 0x0000_0100_0000_01b3
    }

    /// Ends with a byte no UTF-8 text contains, so "ab" + "c" differs from
    /// "a" + "bc".
    mutating func combine(_ text: String) {
        for byte in text.utf8 { add(byte) }
        add(0xFF)
    }

    mutating func combine(_ number: Int) {
        withUnsafeBytes(of: Int64(number).littleEndian) { $0.forEach { add($0) } }
    }

    mutating func combine(_ number: Double) {
        withUnsafeBytes(of: number.bitPattern.littleEndian) { $0.forEach { add($0) } }
    }

    mutating func combine(_ date: Date) {
        combine(date.timeIntervalSinceReferenceDate)
    }

    // A missing value differs from any present one.
    mutating func combine(_ text: String?) {
        if let text { add(1); combine(text) } else { add(0) }
    }

    mutating func combine(_ number: Double?) {
        if let number { add(1); combine(number) } else { add(0) }
    }

    mutating func combine(_ date: Date?) {
        combine(date?.timeIntervalSinceReferenceDate)
    }
}
