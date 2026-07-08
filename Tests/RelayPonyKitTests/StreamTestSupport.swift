//
//  StreamTestSupport.swift
//  RelayPonyKitTests
//
//  In-memory InputStream / OutputStream helpers so the wire layer is fully testable with no
//  sockets, the same way the Android wire tests run over ByteArray streams.
//

import Foundation

enum MemStream {

    /// Run `body` against an open in-memory OutputStream and return everything written.
    static func write(_ body: (OutputStream) throws -> Void) rethrows -> Data {
        let out = OutputStream.toMemory()
        out.open()
        defer { out.close() }
        try body(out)
        return out.property(forKey: .dataWrittenToMemoryStreamKey) as? Data ?? Data()
    }

    /// An opened InputStream over `data`, ready to read.
    static func reader(_ data: Data) -> InputStream {
        let input = InputStream(data: data)
        input.open()
        return input
    }

    static func randomData(_ size: Int) -> Data {
        if size == 0 { return Data() }
        var d = Data(count: size)
        d.withUnsafeMutableBytes { raw in
            if let base = raw.bindMemory(to: UInt8.self).baseAddress {
                for i in 0..<size { base[i] = UInt8.random(in: 0...UInt8.max) }
            }
        }
        return d
    }
}
