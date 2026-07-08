//
//  StreamIO.swift
//  RelayPonyKit
//
//  Byte and big-endian integer helpers over the ByteReader / ByteWriter abstraction, plus a
//  readFully that loops over short reads. These mirror the byte helpers in the Android
//  WireProtocol so the two wire implementations stay identical.
//

import Foundation

enum StreamIO {

    // MARK: - Writing

    static func writeByte(_ out: ByteWriter, _ b: UInt8) throws {
        try out.write(Data([b]))
    }

    static func writeU32(_ out: ByteWriter, _ v: Int) throws {
        let u = UInt32(truncatingIfNeeded: v)
        try out.write(Data([
            UInt8((u >> 24) & 0xff),
            UInt8((u >> 16) & 0xff),
            UInt8((u >> 8) & 0xff),
            UInt8(u & 0xff),
        ]))
    }

    static func appendU16(_ data: inout Data, _ v: Int) {
        data.append(UInt8((v >> 8) & 0xff))
        data.append(UInt8(v & 0xff))
    }

    static func writeAll(_ data: Data, to out: ByteWriter) throws {
        try out.write(data)
    }

    // MARK: - Reading

    /// Read one byte, or nil at clean EOF (nothing left to read).
    static func readByteOrEOF(_ input: ByteReader) throws -> UInt8? {
        let d = try input.read(maxLength: 1)
        if d.isEmpty { return nil }
        return d[d.startIndex]
    }

    static func readU32(_ input: ByteReader) throws -> Int {
        let b = try readFully(input, maxLength: 4)
        if b.count != 4 { throw WireProtocol.WireError.truncatedFrame(wanted: 4, got: b.count) }
        let bytes = [UInt8](b)
        return (Int(bytes[0]) << 24) | (Int(bytes[1]) << 16) | (Int(bytes[2]) << 8) | Int(bytes[3])
    }

    /// Read exactly `maxLength` bytes, looping over short reads. Returns fewer than `maxLength`
    /// bytes only at EOF.
    static func readFully(_ input: ByteReader, maxLength: Int) throws -> Data {
        if maxLength == 0 { return Data() }
        var acc = Data()
        acc.reserveCapacity(maxLength)
        while acc.count < maxLength {
            let chunk = try input.read(maxLength: maxLength - acc.count)
            if chunk.isEmpty { break }  // EOF
            acc.append(chunk)
        }
        return acc
    }
}
