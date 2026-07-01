//
//  WireCodecTests.swift
//  RelayPonyKitTests
//
//  Mirrors the Android transport WireCodecTests: frame round trips, EOF behavior, the unicode
//  HELLO round trip, truncation rejection, and the frame-chunk bridge round trip across sizes
//  that straddle the 64 KiB chunk boundary.
//

import XCTest
@testable import RelayPonyCore

final class WireCodecTests: XCTestCase {

    func testFrame_roundTrips() throws {
        let payload = MemStream.randomData(1000)
        let wire = try MemStream.write { out in
            try WireProtocol.writeFrame(out, type: WireProtocol.manifest, payload: payload)
        }
        let frame = try XCTUnwrap(try WireProtocol.readFrame(MemStream.reader(wire)))
        XCTAssertEqual(frame.type, WireProtocol.manifest)
        XCTAssertEqual(frame.payload, payload)
    }

    func testReadFrame_returnsNilAtEOF() throws {
        XCTAssertNil(try WireProtocol.readFrame(MemStream.reader(Data())))
    }

    func testHello_roundTrips_withUnicode() throws {
        let name = "Kevin's Phone \u{00e9}\u{00f1}"
        let handle = "age1qwertyexample"
        let wire = try MemStream.write { out in
            try WireProtocol.writeHello(out, schemeId: 0x01, deviceName: name, recipientHandle: handle)
        }
        let hello = try WireProtocol.readHello(MemStream.reader(wire))
        XCTAssertEqual(hello.version, WireProtocol.wireVersion)
        XCTAssertEqual(hello.schemeId, 0x01)
        XCTAssertEqual(hello.deviceName, name)
        XCTAssertEqual(hello.recipientHandle, handle)
    }

    func testTruncatedFrame_throws() {
        // type=MANIFEST, length declares 100 bytes, but no payload follows.
        let bytes = Data([WireProtocol.manifest, 0, 0, 0, 100])
        XCTAssertThrowsError(try WireProtocol.readFrame(MemStream.reader(bytes)))
    }

    func testChunkBridges_roundTripFileBody_acrossSizes() throws {
        let sizes = [0, 1, 100, 65_535, 65_536, 65_537, 200_000]
        for size in sizes {
            let data = MemStream.randomData(size)

            let wire = try MemStream.write { out in
                try WireProtocol.writeFrame(out, type: WireProtocol.fileBegin, payload: Data())
                let sink = FrameChunkSink(out: out)
                // Write with awkward splits to prove the bridge is split-agnostic.
                var o = 0
                for w in [7, 1, 65_000, 5_000, size] {
                    let take = Swift.min(w, size - o)
                    if take > 0 {
                        try sink.write(data.subdata(in: o..<(o + take)))
                        o += take
                    }
                }
                try sink.finish()
                try WireProtocol.writeFrame(out, type: WireProtocol.fileEnd, payload: Data())
                try WireProtocol.writeFrame(out, type: WireProtocol.done, payload: Data())
            }

            let input = MemStream.reader(wire)
            let begin = try XCTUnwrap(try WireProtocol.readFrame(input))
            XCTAssertEqual(begin.type, WireProtocol.fileBegin, "FILE_BEGIN missing at size \(size)")
            let body = try FrameChunkSource(input: input).readAll()
            XCTAssertEqual(body, data, "file body mismatch at size \(size)")
            let done = try XCTUnwrap(try WireProtocol.readFrame(input))
            XCTAssertEqual(done.type, WireProtocol.done, "DONE not positioned correctly at size \(size)")
        }
    }
}
