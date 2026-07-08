//
//  FrameChunk.swift
//  RelayPonyKit
//
//  Bridges between a continuous stream of file-body bytes and the FILE_CHUNK framing on the
//  wire. Ports of the Android FrameChunkOutputStream / FrameChunkInputStream:
//
//    FrameChunkSink   - bytes written here are buffered and emitted as FILE_CHUNK frames, at most
//                       `chunkSize` each. Call `finish()` to flush the final partial chunk. The
//                       caller frames FILE_BEGIN before and FILE_END after.
//    FrameChunkSource - presents the concatenated FILE_CHUNK payloads as a byte source, returning
//                       empty at FILE_END (which it consumes, leaving the reader positioned at the
//                       next frame).
//
//  Composition over ByteWriter / ByteReader, so the wire layer stays simple and fully testable in
//  memory and runs unchanged over a live connection.
//

import Foundation

/// Send side: accepts file-body bytes, emits them as FILE_CHUNK frames.
public final class FrameChunkSink {
    private let out: ByteWriter
    private let chunkSize: Int
    private var buf: Data

    public init(out: ByteWriter, chunkSize: Int = 64 * 1024) {
        self.out = out
        self.chunkSize = chunkSize
        self.buf = Data()
        self.buf.reserveCapacity(chunkSize)
    }

    /// Buffer `data`, emitting a FILE_CHUNK frame whenever a full `chunkSize` accumulates.
    /// Split-agnostic: the caller can write in any sized pieces.
    public func write(_ data: Data) throws {
        var offset = data.startIndex
        let end = data.endIndex
        while offset < end {
            let take = Swift.min(chunkSize - buf.count, end - offset)
            buf.append(data.subdata(in: offset..<(offset + take)))
            offset += take
            if buf.count == chunkSize { try flushChunk() }
        }
    }

    private func flushChunk() throws {
        if buf.isEmpty { return }
        try WireProtocol.writeFrame(out, type: WireProtocol.fileChunk, payload: buf)
        buf.removeAll(keepingCapacity: true)
    }

    /// Flush the final partial chunk. Does not emit FILE_END (the caller frames that).
    public func finish() throws {
        try flushChunk()
    }
}

/// Receive side: reads FILE_CHUNK frames, presents their concatenated payloads.
public final class FrameChunkSource {
    private let input: ByteReader
    private var cur: Data = Data()
    private var pos: Int = 0
    private var ended = false

    public init(input: ByteReader) {
        self.input = input
    }

    /// Ensure `cur` has unread bytes. Returns false once FILE_END has been consumed.
    private func fill() throws -> Bool {
        if pos < cur.count { return true }
        if ended { return false }
        guard let frame = try WireProtocol.readFrame(input) else {
            throw WireProtocol.WireError.unexpectedEOF
        }
        switch frame.type {
        case WireProtocol.fileChunk:
            cur = frame.payload
            pos = 0
            return cur.isEmpty ? try fill() : true
        case WireProtocol.fileEnd:
            ended = true
            return false
        default:
            throw WireProtocol.WireError.unexpectedType(frame.type)
        }
    }

    /// Return up to `maxLength` bytes of file body, or empty Data at end of body.
    public func read(maxLength: Int) throws -> Data {
        if !(try fill()) { return Data() }
        let take = Swift.min(maxLength, cur.count - pos)
        let start = cur.startIndex + pos
        let out = cur.subdata(in: start..<(start + take))
        pos += take
        return out
    }

    /// Read the entire file body to its FILE_END.
    public func readAll() throws -> Data {
        var acc = Data()
        while true {
            let chunk = try read(maxLength: 64 * 1024)
            if chunk.isEmpty { break }
            acc.append(chunk)
        }
        return acc
    }
}
