//
//  Sas.swift
//  RelayPonyKit
//
//  Short Authentication String: the no-camera pairing fallback, ported from the Android
//  com.relaypony.session.pairing.Sas. Both devices compute the same code from the pair of handles
//  and the users compare it aloud, like Signal safety numbers. Symmetric by construction (the
//  handles are sorted first), so it does not matter which device shows it.
//
//  code = SHA256( sorted[0] UTF-8 || 0x00 || sorted[1] UTF-8 ), take the first 4 bytes as a
//  big-endian uint32, then value mod 10^digits, zero-padded to `digits` (default 6).
//

import Foundation
import CryptoKit

public enum Sas {
    public static func code(_ handleA: String, _ handleB: String, digits: Int = 6) -> String {
        precondition((1...9).contains(digits), "digits out of range")
        let sorted = [handleA, handleB].sorted()

        var hasher = SHA256()
        hasher.update(data: Data(sorted[0].utf8))
        hasher.update(data: Data([0]))
        hasher.update(data: Data(sorted[1].utf8))
        let h = Array(hasher.finalize())

        let v = (UInt64(h[0]) << 24) | (UInt64(h[1]) << 16) | (UInt64(h[2]) << 8) | UInt64(h[3])
        let mod = (1...digits).reduce(UInt64(1)) { acc, _ in acc * 10 }
        let s = String(v % mod)
        return String(repeating: "0", count: max(0, digits - s.count)) + s
    }
}
