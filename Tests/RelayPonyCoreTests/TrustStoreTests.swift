//
//  TrustStoreTests.swift
//  RelayPonyKitTests
//
//  Trust store behavior and pairing classification. The FileTrustStore test writes to a temp file
//  and re-opens it with a second instance to simulate an app relaunch, which is the one piece of
//  Phase 3 persistence that otherwise needs a device.
//

import XCTest
@testable import RelayPonyCore

final class TrustStoreTests: XCTestCase {

    func testInMemory_pinIsPinnedGetRemove() throws {
        let store = InMemoryTrustStore()
        XCTAssertFalse(store.isPinned("age1aaa"))

        try store.pin(handle: "age1aaa", name: "Alice", nowMs: 123)
        XCTAssertTrue(store.isPinned("age1aaa"))
        XCTAssertEqual(
            store.get("age1aaa"),
            PinnedDevice(recipientHandle: "age1aaa", name: "Alice", pinnedAtEpochMs: 123)
        )

        try store.remove("age1aaa")
        XCTAssertFalse(store.isPinned("age1aaa"))
        XCTAssertNil(store.get("age1aaa"))
    }

    func testInMemory_allPreservesInsertionOrder() throws {
        let store = InMemoryTrustStore()
        try store.pin(handle: "age1a", name: "A", nowMs: 1)
        try store.pin(handle: "age1b", name: "B", nowMs: 2)
        try store.pin(handle: "age1c", name: "C", nowMs: 3)
        XCTAssertEqual(store.all().map { $0.recipientHandle }, ["age1a", "age1b", "age1c"])
    }

    func testPin_emptyHandleThrows() {
        let store = InMemoryTrustStore()
        XCTAssertThrowsError(try store.pin(handle: "", name: "x", nowMs: 0)) { error in
            XCTAssertEqual(error as? TrustStoreError, .emptyHandle)
        }
    }

    func testFileStore_persistsAcrossInstances() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("relaypony_trust_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }

        let first = try FileTrustStore(fileURL: url)
        try first.pin(handle: "age1persist", name: "Jesse", nowMs: 999)

        // A new instance reading the same file simulates an app relaunch.
        let reopened = try FileTrustStore(fileURL: url)
        XCTAssertTrue(reopened.isPinned("age1persist"))
        XCTAssertEqual(reopened.get("age1persist")?.name, "Jesse")
        XCTAssertEqual(reopened.get("age1persist")?.pinnedAtEpochMs, 999)

        try reopened.remove("age1persist")
        let afterRemoval = try FileTrustStore(fileURL: url)
        XCTAssertFalse(afterRemoval.isPinned("age1persist"))
    }

    func testPairing_classifyAndOneTap() throws {
        let store = InMemoryTrustStore()
        XCTAssertEqual(Pairing.classify(advertisedHandle: "age1x", store: store), .unknown)
        XCTAssertFalse(Pairing.canSendOneTap(advertisedHandle: "age1x", store: store))

        try Pairing.pin(recipientHandle: "age1x", name: "X", store: store)
        XCTAssertEqual(Pairing.classify(advertisedHandle: "age1x", store: store), .pinned)
        XCTAssertTrue(Pairing.canSendOneTap(advertisedHandle: "age1x", store: store))
    }
}
