//
//  FileNamesTests.swift
//  RelayPonyKitTests
//
//  Ported from the Android FileNamesTests.
//

import XCTest
@testable import RelayPonyCore

final class FileNamesTests: XCTestCase {

    func testKeepsOrdinaryNames() {
        XCTAssertEqual(FileNames.sanitize("photo.jpg"), "photo.jpg")
        XCTAssertEqual(FileNames.sanitize("My Report (v2).pdf"), "My Report (v2).pdf")
    }

    func testStripsDirectoryTraversal() {
        XCTAssertEqual(FileNames.sanitize("../../etc/passwd"), "passwd")
        XCTAssertEqual(FileNames.sanitize("C:\\Windows\\x"), "x")
        XCTAssertEqual(FileNames.sanitize("a/b/c.txt"), "c.txt")
    }

    func testCollapsesDotOnlyAndEmptyToFallback() {
        XCTAssertEqual(FileNames.sanitize(".."), "file.bin")
        XCTAssertEqual(FileNames.sanitize("."), "file.bin")
        XCTAssertEqual(FileNames.sanitize(""), "file.bin")
        XCTAssertEqual(FileNames.sanitize(nil), "file.bin")
        XCTAssertEqual(FileNames.sanitize("   "), "file.bin")
    }

    func testReplacesControlCharacters() {
        XCTAssertEqual(FileNames.sanitize("a\u{0001}b"), "a_b")
    }

    func testHonoursCustomFallback() {
        XCTAssertEqual(FileNames.sanitize("", fallback: "download"), "download")
    }
}
