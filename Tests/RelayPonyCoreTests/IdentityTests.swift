//
//  IdentityTests.swift
//  RelayPonyKitTests
//
//  Identity lifecycle, tested against the in-memory store so it runs solo with no device and no
//  keychain. First-run generation, persistence across "launches", recovery from a corrupt stored
//  secret, and confirmation that the persisted secret reconstructs the same handle.
//

import XCTest
import AgePonyCore
@testable import RelayPonyCore

final class IdentityTests: XCTestCase {

    func testFirstRun_generatesAndPersists() throws {
        let store = InMemoryIdentityStore()
        XCTAssertNil(try store.loadSecret())

        let loaded = try DeviceIdentity.loadOrCreate(store: store)
        XCTAssertTrue(loaded.recipientHandle.hasPrefix("age1"))

        let persisted = try XCTUnwrap(try store.loadSecret())
        XCTAssertTrue(persisted.hasPrefix("AGE-SECRET-KEY-1"))
    }

    func testSecondRun_returnsSameIdentity() throws {
        let store = InMemoryIdentityStore()
        let first = try DeviceIdentity.loadOrCreate(store: store)
        let second = try DeviceIdentity.loadOrCreate(store: store)
        XCTAssertEqual(first.recipientHandle, second.recipientHandle)
    }

    func testCorruptStoredSecret_regenerates() throws {
        let store = InMemoryIdentityStore(secret: "not-a-valid-age-secret")
        let loaded = try DeviceIdentity.loadOrCreate(store: store)
        XCTAssertTrue(loaded.recipientHandle.hasPrefix("age1"))
        // The corrupt value was replaced with a valid secret.
        let persisted = try XCTUnwrap(try store.loadSecret())
        XCTAssertTrue(persisted.hasPrefix("AGE-SECRET-KEY-1"))
    }

    func testPersistedSecret_reconstructsSameHandle() throws {
        let store = InMemoryIdentityStore()
        let loaded = try DeviceIdentity.loadOrCreate(store: store)
        let secret = try XCTUnwrap(try store.loadSecret())
        let rebuilt = try X25519Identity(ageIdentity: secret)
        XCTAssertEqual(rebuilt.ageRecipient, loaded.recipientHandle)
    }
}
