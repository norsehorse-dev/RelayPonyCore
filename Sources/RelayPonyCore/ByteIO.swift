//
//  ByteIO.swift
//  RelayPonyKit
//
//  A minimal synchronous byte transport. The wire stack (framing, HELLO codec, chunk bridges,
//  session) is written against these two protocols rather than Foundation's InputStream /
//  OutputStream directly, so the same code runs over an in-memory loopback in tests, over a file,
//  and over a live NWConnection (which gets a blocking adapter in the network layer) without any
//  Stream subclassing.
//
//  InputStream and OutputStream conform here, so existing callers and tests that pass those types
//  keep working unchanged.
//

import Foundation

public protocol ByteReader {
    /// Read up to `maxLength` bytes. Returns empty Data only at end of stream. May return fewer
    /// than `maxLength` bytes on a short read; callers needing an exact count must loop. Throws on
    /// a read error.
    func read(maxLength: Int) throws -> Data
}

public protocol ByteWriter {
    /// Write all of `data`, looping over short writes as needed. Throws on a write error.
    func write(_ data: Data) throws
}

public enum ByteIOError: Error, Equatable {
    case readFailed
    case writeFailed
}

extension InputStream: ByteReader {
    public func read(maxLength: Int) throws -> Data {
        if maxLength == 0 { return Data() }
        var buffer = Data(count: maxLength)
        let n = buffer.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Int in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return self.read(base, maxLength: maxLength)
        }
        if n < 0 { throw ByteIOError.readFailed }
        if n == 0 { return Data() }
        return n == maxLength ? buffer : buffer.subdata(in: 0..<n)
    }
}

extension OutputStream: ByteWriter {
    public func write(_ data: Data) throws {
        if data.isEmpty { return }
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var total = 0
            while total < data.count {
                let n = self.write(base + total, maxLength: data.count - total)
                if n <= 0 { throw ByteIOError.writeFailed }
                total += n
            }
        }
    }
}
