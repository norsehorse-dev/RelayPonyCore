//
//  ManifestTests.swift
//  RelayPonyKitTests
//
//  Confirms the Codable Manifest matches the Android JSON field for field, round trips, and
//  carries file sizes as Int64 so large files survive.
//

import XCTest
@testable import RelayPonyCore

final class ManifestTests: XCTestCase {

    func testDecode_androidStyleJSON() throws {
        let json = Data(#"{"files":[{"name":"notes.txt","size":2048,"mime":"text/plain"}]}"#.utf8)
        let m = try Manifest.decode(json)
        XCTAssertEqual(m.files.count, 1)
        XCTAssertEqual(m.files[0].name, "notes.txt")
        XCTAssertEqual(m.files[0].size, 2048)
        XCTAssertEqual(m.files[0].mime, "text/plain")
    }

    func testRoundTrip() throws {
        let m = Manifest(files: [
            FileEntry(name: "a.txt", size: 0, mime: "text/plain"),
            FileEntry(name: "b.bin", size: 65_536, mime: "application/octet-stream"),
        ])
        let back = try Manifest.decode(try m.encodedJSON())
        XCTAssertEqual(back, m)
    }

    func testSize_isInt64() throws {
        // A size beyond Int32 must survive the round trip (large file support).
        let big: Int64 = 5_000_000_000
        let m = Manifest(files: [FileEntry(name: "huge.mov", size: big, mime: "video/quicktime")])
        let back = try Manifest.decode(try m.encodedJSON())
        XCTAssertEqual(back.files[0].size, big)
    }
}
