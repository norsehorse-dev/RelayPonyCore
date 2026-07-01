//
//  CryptoSmokeTests.swift
//  RelayPonyKitTests
//
//  Phase 1 smoke: confirm AgePonyCore is reachable from the package and round-trips both ways,
//  buffered and streaming, so the crypto seam RelayPony depends on is wired correctly.
//

import XCTest
import AgePonyCore
@testable import RelayPonyCore

final class CryptoSmokeTests: XCTestCase {

    func testBufferedRoundTrip() throws {
        let id = X25519Identity.generate()
        let r = try X25519Recipient(ageRecipient: id.ageRecipient)
        let pt = Data("relaypony smoke".utf8)
        let ct = try Age.encrypt(plaintext: pt, to: [r])
        XCTAssertEqual(try Age.decrypt(ciphertext: ct, identities: [id]), pt)
    }

    func testStreamingRoundTrip() throws {
        let id = X25519Identity.generate()
        let r = try X25519Recipient(ageRecipient: id.ageRecipient)
        let pt = Data((0..<(64 * 1024 * 2 + 13)).map { UInt8($0 % 256) })

        let ctIn = InputStream(data: pt)
        let ctOut = OutputStream.toMemory()
        try Age.encryptStream(plaintext: ctIn, to: [r], into: ctOut)
        ctOut.close()
        let ct = ctOut.property(forKey: .dataWrittenToMemoryStreamKey) as? Data ?? Data()

        let ptIn = InputStream(data: ct)
        let ptOut = OutputStream.toMemory()
        try Age.decryptStream(ciphertext: ptIn, identities: [id], into: ptOut)
        ptOut.close()
        let back = ptOut.property(forKey: .dataWrittenToMemoryStreamKey) as? Data ?? Data()

        XCTAssertEqual(back, pt)
    }
}
