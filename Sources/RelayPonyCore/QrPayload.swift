//
//  QrPayload.swift
//  RelayPonyKit
//
//  The content of a pairing QR code, ported byte-for-byte from the Android
//  com.relaypony.session.pairing.QrPayload so a code shown on one platform scans on the other.
//
//  Wire form (one QR-friendly line):
//    RP<version>|<schemeId 2-hex lowercase>|<recipientHandle>|<form-url-encoded deviceName>
//    e.g. RP1|01|age1realhandle|Kevins+Phone
//
//  The name uses application/x-www-form-urlencoded exactly as Java's URLEncoder.encode(name,
//  "UTF-8") produces it: space becomes "+", the set A-Za-z0-9.-*_ stays literal, everything else
//  becomes %XX over the UTF-8 bytes with uppercase hex. (An Android source comment showing "%20"
//  for the space is wrong; the real output is "+".) Decoding reverses both "+" and "%XX".
//
//  Pairing carries identity out of band so a peer can be pinned without trusting the mDNS TXT
//  record. No host/port here: peers are still found over Bonjour; the QR's only job is key pinning.
//

import Foundation

public struct QrPayload: Equatable {

    public static let currentVersion = 1

    public let version: Int
    public let schemeId: UInt8
    public let recipientHandle: String
    public let deviceName: String

    public init(version: Int, schemeId: UInt8, recipientHandle: String, deviceName: String) {
        self.version = version
        self.schemeId = schemeId
        self.recipientHandle = recipientHandle
        self.deviceName = deviceName
    }

    public enum QrError: Error, Equatable {
        case versionOutOfRange
        case emptyHandle
        case malformed(String)
    }

    public func encode() throws -> String {
        guard (0...99).contains(version) else { throw QrError.versionOutOfRange }
        guard !recipientHandle.isEmpty else { throw QrError.emptyHandle }
        let name = QrPayload.formURLEncode(deviceName)
        let scheme = String(format: "%02x", Int(schemeId))
        return "RP\(version)|\(scheme)|\(recipientHandle)|\(name)"
    }

    public static func decode(_ text: String) throws -> QrPayload {
        let parts = text.components(separatedBy: "|")
        guard parts.count == 4 else { throw QrError.malformed("expected 4 fields") }
        guard parts[0].hasPrefix("RP") else { throw QrError.malformed("not a RelayPony payload") }
        guard let version = Int(parts[0].dropFirst(2)) else { throw QrError.malformed("bad version") }
        guard let scheme = UInt8(parts[1], radix: 16) else { throw QrError.malformed("bad scheme") }
        let handle = parts[2]
        guard !handle.isEmpty else { throw QrError.emptyHandle }
        let name = QrPayload.formURLDecode(parts[3])
        return QrPayload(version: version, schemeId: scheme, recipientHandle: handle, deviceName: name)
    }

    // MARK: - Java-compatible x-www-form-urlencoded

    private static let unreserved: Set<UInt8> =
        Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-*_".utf8)

    static func formURLEncode(_ s: String) -> String {
        var out = ""
        for byte in s.utf8 {
            if byte == UInt8(ascii: " ") {
                out.append("+")
            } else if unreserved.contains(byte) {
                out.unicodeScalars.append(UnicodeScalar(byte))
            } else {
                out.append("%")
                out.append(String(format: "%02X", Int(byte)))
            }
        }
        return out
    }

    static func formURLDecode(_ s: String) -> String {
        var bytes = [UInt8]()
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "+" {
                bytes.append(UInt8(ascii: " "))
                i += 1
            } else if c == "%", i + 2 < chars.count,
                      let b = UInt8(String(chars[(i + 1)...(i + 2)]), radix: 16) {
                bytes.append(b)
                i += 3
            } else {
                bytes.append(contentsOf: String(c).utf8)
                i += 1
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

public extension Pairing {
    /// Pin a peer from a scanned QR payload. After this, that peer becomes one-tap sendable.
    static func pinScanned(_ payload: QrPayload, store: TrustStore) throws {
        try pin(recipientHandle: payload.recipientHandle, name: payload.deviceName, store: store)
    }
}
