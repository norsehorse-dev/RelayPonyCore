//
//  Session.swift
//  RelayPonyKit
//
//  Session orchestration: ties the age crypto to the wire framing. One transfer, one direction
//  (sender -> receiver), ending in DONE, over any ByteReader / ByteWriter pair, including an
//  in-memory loopback for tests and a live NWConnection in the network layer. Ported from the
//  Android Session.
//
//  Order: HELLO, MANIFEST (age-encrypted file list), then per file FILE_BEGIN / file body / FILE_END,
//  then DONE. See PROTOCOL.md.
//
//  Crypto note: the manifest is small and stays whole-buffer. Each file body is encrypted and
//  decrypted with the streaming age API so memory stays bounded for large files. Because the
//  streaming output is byte-identical to the buffered output, the wire format is unchanged and this
//  still interoperates with Android. The bridge between the streaming crypto (Foundation Streams)
//  and the wire (ByteReader / ByteWriter) is a short-lived temp ciphertext file on each side, which
//  keeps memory bounded without any Stream subclassing.
//

import Foundation
import AgePonyCore

/// A file to send: metadata plus the on-disk URL to stream its bytes from.
public struct OutgoingFile {
    public let name: String
    public let mime: String
    public let size: Int64
    public let url: URL

    public init(name: String, mime: String, size: Int64, url: URL) {
        self.name = name
        self.mime = mime
        self.size = size
        self.url = url
    }
}

/// Provides a destination for each incoming file. The session streams decrypted bytes straight into
/// the URL the sink hands back, then tells the sink the file is complete.
public protocol FileSink {
    func makeDestinationURL(for entry: FileEntry) throws -> URL
    func didReceive(_ entry: FileEntry, at url: URL) throws
}

/// What a completed receive yields: the manifest plus who sent it (from the HELLO frame).
public struct ReceiveResult: Equatable {
    public let manifest: Manifest
    public let senderName: String
    public let senderHandle: String
}

public enum SessionError: Error, Equatable {
    /// The receiver's scheme does not match the scheme the sender advertised in HELLO.
    case unsupportedScheme(expected: UInt8, got: UInt8)
    /// Frames arrived out of the expected order.
    case protocolError(String)
    /// A local file could not be opened for streaming.
    case fileIO(String)
}

public enum Session {

    /// Scheme byte for age, written into and checked against HELLO.
    public static let schemeAge: UInt8 = 0x01

    // MARK: - Send

    public static func send(
        recipients: [any AgeRecipient],
        deviceName: String,
        senderRecipientHandle: String,
        files: [OutgoingFile],
        out: ByteWriter,
        onProgress: ((Int64, Int64) -> Void)? = nil
    ) throws {
        try WireProtocol.writeHello(
            out,
            schemeId: schemeAge,
            deviceName: deviceName,
            recipientHandle: senderRecipientHandle
        )

        let totalBytes = files.reduce(Int64(0)) { $0 + $1.size }
        var sentBytes: Int64 = 0
        onProgress?(0, totalBytes)

        // Manifest: age-encrypt the JSON to the recipients, carry it as the MANIFEST frame payload.
        let manifest = Manifest(files: files.map { FileEntry(name: $0.name, size: $0.size, mime: $0.mime) })
        let manifestJSON = try manifest.encodedJSON()
        let encryptedManifest = try Age.encrypt(plaintext: manifestJSON, to: recipients)
        try WireProtocol.writeFrame(out, type: WireProtocol.manifest, payload: encryptedManifest)

        for file in files {
            try WireProtocol.writeFrame(out, type: WireProtocol.fileBegin, payload: Data())
            let base = sentBytes
            try streamFileBody(file, recipients: recipients, out: out) { framed, cipherTotal in
                // Scale this file's ciphertext progress onto its plaintext size for a smooth bar.
                let within = cipherTotal > 0 ? Int64(Double(file.size) * Double(framed) / Double(cipherTotal)) : 0
                onProgress?(base + within, totalBytes)
            }
            try WireProtocol.writeFrame(out, type: WireProtocol.fileEnd, payload: Data())

            sentBytes += file.size
            onProgress?(sentBytes, totalBytes)
        }

        try WireProtocol.writeFrame(out, type: WireProtocol.done, payload: Data())
    }

    /// Encrypt one file from disk to a temp ciphertext file, then frame that ciphertext onto the
    /// wire in chunks. Memory stays bounded: only one chunk is held at a time.
    private static func streamFileBody(
        _ file: OutgoingFile,
        recipients: [any AgeRecipient],
        out: ByteWriter,
        onChunk: ((_ framed: Int64, _ cipherTotal: Int64) -> Void)? = nil
    ) throws {
        let cipherURL = makeTempURL()
        defer { try? FileManager.default.removeItem(at: cipherURL) }

        guard let plainIn = InputStream(url: file.url) else {
            throw SessionError.fileIO("cannot open \(file.url.lastPathComponent) for reading")
        }
        guard let cipherOut = OutputStream(url: cipherURL, append: false) else {
            throw SessionError.fileIO("cannot open a temporary file for encryption")
        }
        plainIn.open()
        cipherOut.open()
        try Age.encryptStream(plaintext: plainIn, to: recipients, into: cipherOut)
        plainIn.close()
        cipherOut.close()

        let cipherTotal = fileSize(at: cipherURL)

        guard let cipherIn = InputStream(url: cipherURL) else {
            throw SessionError.fileIO("cannot reopen the encrypted file")
        }
        cipherIn.open()
        defer { cipherIn.close() }

        let sink = FrameChunkSink(out: out)
        let bufferSize = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        var framed: Int64 = 0
        while true {
            let n = cipherIn.read(&buffer, maxLength: bufferSize)
            if n < 0 { throw SessionError.fileIO("reading the encrypted file failed") }
            if n == 0 { break }
            try sink.write(Data(buffer[0..<n]))
            framed += Int64(n)
            onChunk?(framed, cipherTotal)
        }
        try sink.finish()
    }

    // MARK: - Receive

    public static func receive(
        identity: any AgeIdentity,
        input: ByteReader,
        sink: FileSink,
        onProgress: ((Int64, Int64) -> Void)? = nil
    ) throws -> ReceiveResult {
        let hello = try WireProtocol.readHello(input)
        guard hello.schemeId == schemeAge else {
            throw SessionError.unsupportedScheme(expected: schemeAge, got: hello.schemeId)
        }

        guard let manifestFrame = try WireProtocol.readFrame(input) else {
            throw SessionError.protocolError("expected MANIFEST, got EOF")
        }
        guard manifestFrame.type == WireProtocol.manifest else {
            throw SessionError.protocolError("expected MANIFEST frame, got type \(manifestFrame.type)")
        }
        let manifestJSON = try Age.decrypt(ciphertext: manifestFrame.payload, identities: [identity])
        let manifest = try Manifest.decode(manifestJSON)

        let totalBytes = manifest.files.reduce(Int64(0)) { $0 + $1.size }
        var receivedBytes: Int64 = 0
        onProgress?(0, totalBytes)

        for entry in manifest.files {
            guard let begin = try WireProtocol.readFrame(input) else {
                throw SessionError.protocolError("expected FILE_BEGIN, got EOF")
            }
            guard begin.type == WireProtocol.fileBegin else {
                throw SessionError.protocolError("expected FILE_BEGIN frame, got type \(begin.type)")
            }

            let destination = try sink.makeDestinationURL(for: entry)
            let base = receivedBytes
            try streamFileBodyToDisk(identity: identity, input: input, destination: destination) { received in
                // Ciphertext is about the plaintext size; cap so the bar never overshoots this file.
                let within = min(received, entry.size)
                onProgress?(base + within, totalBytes)
            }
            try sink.didReceive(entry, at: destination)

            receivedBytes += entry.size
            onProgress?(receivedBytes, totalBytes)
        }

        guard let done = try WireProtocol.readFrame(input) else {
            throw SessionError.protocolError("expected DONE, got EOF")
        }
        guard done.type == WireProtocol.done else {
            throw SessionError.protocolError("expected DONE frame, got type \(done.type)")
        }

        return ReceiveResult(manifest: manifest, senderName: hello.deviceName, senderHandle: hello.recipientHandle)
    }

    /// Spool one file's incoming FILE_CHUNK frames to a temp ciphertext file, then decrypt-stream
    /// that file straight into `destination`. Memory stays bounded throughout.
    private static func streamFileBodyToDisk(
        identity: any AgeIdentity,
        input: ByteReader,
        destination: URL,
        onChunk: ((Int64) -> Void)? = nil
    ) throws {
        let cipherURL = makeTempURL()
        defer { try? FileManager.default.removeItem(at: cipherURL) }

        guard let cipherOut = OutputStream(url: cipherURL, append: false) else {
            throw SessionError.fileIO("cannot open a temporary file for the incoming data")
        }
        cipherOut.open()
        let body = FrameChunkSource(input: input)
        var received: Int64 = 0
        while true {
            let chunk = try body.read(maxLength: 64 * 1024)
            if chunk.isEmpty { break }
            try writeAll(chunk, to: cipherOut)
            received += Int64(chunk.count)
            onChunk?(received)
        }
        cipherOut.close()

        guard let cipherIn = InputStream(url: cipherURL) else {
            throw SessionError.fileIO("cannot reopen the received data")
        }
        guard let plainOut = OutputStream(url: destination, append: false) else {
            throw SessionError.fileIO("cannot open \(destination.lastPathComponent) for writing")
        }
        cipherIn.open()
        plainOut.open()
        defer { cipherIn.close(); plainOut.close() }
        try Age.decryptStream(ciphertext: cipherIn, identities: [identity], into: plainOut)
    }

    // MARK: - Helpers

    static func makeTempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("relaypony-\(UUID().uuidString).tmp")
    }

    static func fileSize(at url: URL) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func writeAll(_ data: Data, to stream: OutputStream) throws {
        if data.isEmpty { return }
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var total = 0
            while total < data.count {
                let n = stream.write(base + total, maxLength: data.count - total)
                if n <= 0 { throw SessionError.fileIO("writing to disk failed") }
                total += n
            }
        }
    }
}
