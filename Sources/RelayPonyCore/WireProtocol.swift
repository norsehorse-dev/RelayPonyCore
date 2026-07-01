//
//  WireProtocol.swift
//  RelayPonyKit
//
//  The RelayPony wire protocol: length-prefixed, scheme-tagged frames. A direct port of the
//  Android transport WireProtocol, kept byte-identical so an iPhone and an Android phone can
//  trade files over shared Wi-Fi. See PROTOCOL.md for the authoritative spec.
//
//  Frame layout: [1 byte type][4 byte big-endian uint32 length][length bytes payload].
//
//  Session order (sender -> receiver):
//    HELLO, MANIFEST, (FILE_BEGIN, FILE_CHUNK*, FILE_END) per file, DONE.
//  ACK is reserved and is not sent in the current one-directional flow.
//
//  HELLO is the only structured frame and uses an explicit binary layout (no JSON):
//    [1 byte wireVersion][1 byte schemeId][2 byte u16 nameLen][name UTF-8]
//    [2 byte u16 handleLen][handle UTF-8]
//
//  This format is frozen at WIRE_VERSION 1; any change is breaking and must bump the version.
//
//  I/O runs over the ByteReader / ByteWriter abstraction so the same code serves an in-memory
//  loopback, a file, or a live NWConnection.
//

import Foundation

public enum WireProtocol {

    public static let wireVersion: Int = 1

    public static let hello: UInt8 = 0x01
    public static let manifest: UInt8 = 0x02
    public static let fileBegin: UInt8 = 0x03
    public static let fileChunk: UInt8 = 0x04
    public static let fileEnd: UInt8 = 0x05
    public static let ack: UInt8 = 0x06       // reserved for a future bidirectional flow; unused
    public static let done: UInt8 = 0x07

    public struct Frame: Equatable {
        public let type: UInt8
        public let payload: Data
        public init(type: UInt8, payload: Data) {
            self.type = type
            self.payload = payload
        }
    }

    public struct Hello: Equatable {
        public let version: Int
        public let schemeId: UInt8
        public let deviceName: String
        public let recipientHandle: String
        public init(version: Int, schemeId: UInt8, deviceName: String, recipientHandle: String) {
            self.version = version
            self.schemeId = schemeId
            self.deviceName = deviceName
            self.recipientHandle = recipientHandle
        }
    }

    public enum WireError: Error, Equatable {
        case truncatedFrame(wanted: Int, got: Int)
        case helloTruncated
        case unexpectedType(UInt8)
        case unexpectedEOF
        case streamReadFailed
        case streamWriteFailed
    }

    // MARK: - Frames

    public static func writeFrame(_ out: ByteWriter, type: UInt8, payload: Data) throws {
        try StreamIO.writeByte(out, type)
        try StreamIO.writeU32(out, payload.count)
        try StreamIO.writeAll(payload, to: out)
    }

    /// Read a frame, or nil at clean EOF (nothing left to read).
    public static func readFrame(_ input: ByteReader) throws -> Frame? {
        guard let t = try StreamIO.readByteOrEOF(input) else { return nil }
        let len = try StreamIO.readU32(input)
        let payload = try StreamIO.readFully(input, maxLength: len)
        if payload.count != len {
            throw WireError.truncatedFrame(wanted: len, got: payload.count)
        }
        return Frame(type: t, payload: payload)
    }

    // MARK: - HELLO

    public static func writeHello(
        _ out: ByteWriter,
        schemeId: UInt8,
        deviceName: String,
        recipientHandle: String
    ) throws {
        let name = Data(deviceName.utf8)
        let handle = Data(recipientHandle.utf8)
        var body = Data()
        body.append(UInt8(wireVersion & 0xff))
        body.append(schemeId)
        StreamIO.appendU16(&body, name.count)
        body.append(name)
        StreamIO.appendU16(&body, handle.count)
        body.append(handle)
        try writeFrame(out, type: hello, payload: body)
    }

    public static func readHello(_ input: ByteReader) throws -> Hello {
        guard let frame = try readFrame(input) else { throw WireError.helloTruncated }
        if frame.type != hello { throw WireError.unexpectedType(frame.type) }

        // Re-base to a 0-indexed Data so the cursor arithmetic below is simple and safe.
        let p = Data(frame.payload)
        var i = 0
        func u8() throws -> Int {
            if i >= p.count { throw WireError.helloTruncated }
            defer { i += 1 }
            return Int(p[i])
        }
        func u16() throws -> Int {
            let hi = try u8()
            let lo = try u8()
            return (hi << 8) | lo
        }
        func take(_ n: Int) throws -> Data {
            if i + n > p.count { throw WireError.helloTruncated }
            let sub = p.subdata(in: i..<(i + n))
            i += n
            return sub
        }

        let version = try u8()
        let scheme = UInt8(try u8())
        let name = String(decoding: try take(try u16()), as: UTF8.self)
        let handle = String(decoding: try take(try u16()), as: UTF8.self)
        return Hello(version: version, schemeId: scheme, deviceName: name, recipientHandle: handle)
    }
}
