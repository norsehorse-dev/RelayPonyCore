//
//  PairingTests.swift
//  RelayPonyKitTests
//
//  Verifies the QR and SAS ports against fixtures computed from the Android logic, so the iOS
//  encoder is byte-for-byte compatible with what an Android phone scans and produces.
//

import XCTest
@testable import RelayPonyCore

final class PairingTests: XCTestCase {

    // MARK: - QrPayload

    func testEncode_matchesAndroidFixture_awkwardName() throws {
        let payload = QrPayload(
            version: QrPayload.currentVersion,
            schemeId: 0x01,
            recipientHandle: "age1qqqexamplehandle0000",
            deviceName: "Kevin's Phone | \u{00e9}\u{00f1} #2"
        )
        let expected = "RP1|01|age1qqqexamplehandle0000|Kevin%27s+Phone+%7C+%C3%A9%C3%B1+%232"
        XCTAssertEqual(try payload.encode(), expected)
    }

    func testEncode_plainNameWithSpace() throws {
        let payload = QrPayload(version: 1, schemeId: 0x01, recipientHandle: "age1realhandle", deviceName: "Kevins Phone")
        XCTAssertEqual(try payload.encode(), "RP1|01|age1realhandle|Kevins+Phone")
    }

    func testRoundTrip_includingAwkwardName() throws {
        let original = QrPayload(
            version: QrPayload.currentVersion,
            schemeId: 0x01,
            recipientHandle: "age1qqqexamplehandle0000",
            deviceName: "Kevin's Phone | \u{00e9}\u{00f1} #2"
        )
        let decoded = try QrPayload.decode(try original.encode())
        XCTAssertEqual(decoded, original)
    }

    func testDecode_handlesPlusAndPercent() throws {
        let decoded = try QrPayload.decode("RP1|01|age1xyz|Kevin%27s+Phone")
        XCTAssertEqual(decoded.deviceName, "Kevin's Phone")
        XCTAssertEqual(decoded.recipientHandle, "age1xyz")
        XCTAssertEqual(decoded.schemeId, 0x01)
        XCTAssertEqual(decoded.version, 1)
    }

    func testDecode_rejectsMalformed() {
        for bad in ["not-a-payload", "RP1|01|age1xx", "XX1|01|age1xx|name"] {
            XCTAssertThrowsError(try QrPayload.decode(bad), "should reject \(bad)")
        }
    }

    func testEncode_rejectsEmptyHandle() {
        let payload = QrPayload(version: 1, schemeId: 0x01, recipientHandle: "", deviceName: "x")
        XCTAssertThrowsError(try payload.encode())
    }

    // MARK: - SAS

    func testSas_matchesAndroidFixture() {
        XCTAssertEqual(Sas.code("age1aaa", "age1bbb"), "570178")
        XCTAssertEqual(Sas.code("age1aaa", "age1ccc"), "778715")
    }

    func testSas_isSymmetric() {
        XCTAssertEqual(Sas.code("age1aaa", "age1bbb"), Sas.code("age1bbb", "age1aaa"))
    }

    func testSas_lengthAndDistinguishes() {
        XCTAssertEqual(Sas.code("age1aaa", "age1bbb").count, 6)
        XCTAssertNotEqual(Sas.code("age1aaa", "age1bbb"), Sas.code("age1aaa", "age1ccc"))
    }

    // MARK: - Pairing gate (handle-keyed trust)

    func testPinScanned_makesPeerOneTapSendable() throws {
        let store = InMemoryTrustStore()
        let payload = QrPayload(version: 1, schemeId: 0x01, recipientHandle: "age1real", deviceName: "Kevin's Phone")
        try Pairing.pinScanned(payload, store: store)

        XCTAssertEqual(Pairing.classify(advertisedHandle: "age1real", store: store), .pinned)
        XCTAssertTrue(Pairing.canSendOneTap(advertisedHandle: "age1real", store: store))

        XCTAssertEqual(Pairing.classify(advertisedHandle: "age1never", store: store), .unknown)
        XCTAssertFalse(Pairing.canSendOneTap(advertisedHandle: "age1never", store: store))
    }

    func testSpoofedName_withDifferentHandle_isNotTrusted() throws {
        let store = InMemoryTrustStore()
        try Pairing.pinScanned(
            QrPayload(version: 1, schemeId: 0x01, recipientHandle: "age1real", deviceName: "Kevin's Phone"),
            store: store
        )
        // Attacker reuses the display name but advertises its own, unpinned handle.
        XCTAssertFalse(Pairing.canSendOneTap(advertisedHandle: "age1attacker", store: store))
    }
}
