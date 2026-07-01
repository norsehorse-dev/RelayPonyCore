//
//  SessionRoundTripTests.swift
//  RelayPonyKitTests
//
//  Full send-then-receive over an in-memory loopback, now exercising the streaming file path:
//  send streams from real files on disk, receive streams to real destination files. No network.
//

import XCTest
import AgePonyCore
@testable import RelayPonyCore

/// A FileSink that writes each file into a temp directory and remembers where, for assertions.
private final class TempDirSink: FileSink {
    let directory: URL
    private(set) var destinations: [String: URL] = [:]

    init() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("rp-test-in-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func makeDestinationURL(for entry: FileEntry) throws -> URL {
        directory.appendingPathComponent(FileNames.sanitize(entry.name))
    }

    func didReceive(_ entry: FileEntry, at url: URL) throws {
        destinations[entry.name] = url
    }

    func data(forName name: String) -> Data {
        guard let url = destinations[name], let d = try? Data(contentsOf: url) else { return Data() }
        return d
    }
}

final class SessionRoundTripTests: XCTestCase {

    private var scratch: URL!

    override func setUpWithError() throws {
        scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("rp-test-out-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: scratch)
    }

    private func bytesOf(_ count: Int) -> Data {
        Data((0..<count).map { UInt8($0 % 256) })
    }

    private func writeFile(_ name: String, _ data: Data) throws -> URL {
        let url = scratch.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    func testFullSession_roundTripsMultipleFiles() throws {
        let identity = X25519Identity.generate()
        let recipient = try X25519Recipient(ageRecipient: identity.ageRecipient)
        let handle = identity.ageRecipient

        // Include an empty file, a large multi-chunk file, and an exact-chunk-boundary file.
        let contents: [(String, Data)] = [
            ("notes.txt", Data()),
            ("photo.jpg", bytesOf(200_000)),
            ("clip.bin", bytesOf(65_536)),
        ]
        let files = try contents.map { name, data in
            OutgoingFile(name: name, mime: "application/octet-stream", size: Int64(data.count),
                         url: try writeFile(name, data))
        }

        let wire = try MemStream.write { out in
            try Session.send(
                recipients: [recipient],
                deviceName: "Kevins-Phone",
                senderRecipientHandle: handle,
                files: files,
                out: out
            )
        }

        let sink = TempDirSink()
        let result = try Session.receive(identity: identity, input: MemStream.reader(wire), sink: sink)

        XCTAssertEqual(result.senderName, "Kevins-Phone")
        XCTAssertEqual(result.senderHandle, handle)
        XCTAssertEqual(result.manifest.files.map { $0.name }, contents.map { $0.0 })
        for (name, data) in contents {
            XCTAssertEqual(sink.data(forName: name), data, "file \(name) mismatch")
        }
    }

    func testManifest_isEncryptedOnTheWire() throws {
        let identity = X25519Identity.generate()
        let recipient = try X25519Recipient(ageRecipient: identity.ageRecipient)
        let secretName = "tax-return-2025.pdf"
        let files = [
            OutgoingFile(name: secretName, mime: "application/pdf", size: 3,
                         url: try writeFile(secretName, Data([1, 2, 3])))
        ]

        let wire = try MemStream.write { out in
            try Session.send(
                recipients: [recipient],
                deviceName: "dev",
                senderRecipientHandle: "age1sender",
                files: files,
                out: out
            )
        }

        XCTAssertNil(wire.range(of: Data(secretName.utf8)), "plaintext filename leaked onto the wire")
    }

    func testUnsupportedScheme_isRejected() throws {
        let wire = try MemStream.write { out in
            try WireProtocol.writeHello(out, schemeId: 0x02, deviceName: "dev", recipientHandle: "handle")
        }
        let identity = X25519Identity.generate()
        let sink = TempDirSink()

        XCTAssertThrowsError(
            try Session.receive(identity: identity, input: MemStream.reader(wire), sink: sink)
        ) { error in
            guard case SessionError.unsupportedScheme(let expected, let got) = error else {
                return XCTFail("expected unsupportedScheme, got \(error)")
            }
            XCTAssertEqual(expected, 0x01)
            XCTAssertEqual(got, 0x02)
        }
    }

    func testProgress_isMonotonicAndReachesTotal() throws {
        let identity = X25519Identity.generate()
        let recipient = try X25519Recipient(ageRecipient: identity.ageRecipient)
        let handle = identity.ageRecipient

        let contents: [(String, Data)] = [
            ("a.bin", bytesOf(120_000)),
            ("b.bin", bytesOf(80_000)),
        ]
        let files = try contents.map { name, data in
            OutgoingFile(name: name, mime: "application/octet-stream", size: Int64(data.count),
                         url: try writeFile(name, data))
        }
        let total = Int64(contents.reduce(0) { $0 + $1.1.count })

        var sendUpdates: [Int64] = []
        let wire = try MemStream.write { out in
            try Session.send(
                recipients: [recipient], deviceName: "dev", senderRecipientHandle: handle,
                files: files, out: out
            ) { done, reported in
                XCTAssertEqual(reported, total)
                sendUpdates.append(done)
            }
        }
        XCTAssertFalse(sendUpdates.isEmpty)
        XCTAssertEqual(sendUpdates.last, total)
        assertMonotonic(sendUpdates, max: total)

        var recvUpdates: [Int64] = []
        let sink = TempDirSink()
        _ = try Session.receive(identity: identity, input: MemStream.reader(wire), sink: sink) { done, reported in
            XCTAssertEqual(reported, total)
            recvUpdates.append(done)
        }
        XCTAssertFalse(recvUpdates.isEmpty)
        XCTAssertEqual(recvUpdates.last, total)
        assertMonotonic(recvUpdates, max: total)
    }

    private func assertMonotonic(_ values: [Int64], max: Int64) {
        var previous: Int64 = -1
        for value in values {
            XCTAssertGreaterThanOrEqual(value, previous, "progress went backwards")
            XCTAssertLessThanOrEqual(value, max, "progress overshot the total")
            previous = value
        }
    }
}
