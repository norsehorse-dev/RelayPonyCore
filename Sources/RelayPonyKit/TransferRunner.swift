//
//  TransferRunner.swift
//  RelayPonyKit
//
//  High-level send and receive over a live connection. The public API takes only Sendable values
//  (endpoints, strings, Data, URLs) and runs the blocking session on a background queue, so the app
//  layer stays free of Network framework and concurrency plumbing. All the non-Sendable wiring
//  (building recipients, the transport, the session) happens inside here, where `swift test`
//  compile-checks it.
//

import Foundation
import Network
import AgePonyCore

public enum TransferRunner {

    public struct ReceivedFileInfo: Sendable, Equatable {
        public let name: String
        public let url: URL
        public let size: Int64
    }

    public struct ReceiveSummary: Sendable, Equatable {
        public let senderName: String
        public let senderHandle: String
        public let files: [ReceivedFileInfo]
    }

    /// One file queued to send: where it is on disk plus the metadata that goes in the manifest.
    public struct OutgoingFileSpec: Sendable {
        public let url: URL
        public let name: String
        public let mime: String
        public let size: Int64
        public init(url: URL, name: String, mime: String, size: Int64) {
            self.url = url
            self.name = name
            self.mime = mime
            self.size = size
        }
    }

    /// Connect to `endpoint` and send one file, encrypted to `peerRecipientHandle`.
    public static func send(
        to endpoint: NWEndpoint,
        peerRecipientHandle: String,
        senderDeviceName: String,
        senderRecipientHandle: String,
        fileName: String,
        mime: String,
        fileURL: URL,
        fileSize: Int64,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil,
        completion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        send(
            to: endpoint,
            peerRecipientHandle: peerRecipientHandle,
            senderDeviceName: senderDeviceName,
            senderRecipientHandle: senderRecipientHandle,
            files: [OutgoingFileSpec(url: fileURL, name: fileName, mime: mime, size: fileSize)],
            onProgress: onProgress,
            completion: completion
        )
    }

    /// Connect to `endpoint` and send a batch of files in one session, encrypted to
    /// `peerRecipientHandle`. The session carries them as a single manifest with one age stream per
    /// file, so the receiver gets them all in one transfer.
    public static func send(
        to endpoint: NWEndpoint,
        peerRecipientHandle: String,
        senderDeviceName: String,
        senderRecipientHandle: String,
        files: [OutgoingFileSpec],
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil,
        completion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let recipient = try X25519Recipient(ageRecipient: peerRecipientHandle)
                let connection = NWConnection(to: endpoint, using: RelayPonyNetwork.parameters())
                let transport = NWConnectionTransport(connection: connection)
                defer { transport.cancel() }  // runs even if start() throws, so the connection never leaks
                try transport.start()

                let outgoing = files.map {
                    OutgoingFile(name: $0.name, mime: $0.mime, size: $0.size, url: $0.url)
                }
                try Session.send(
                    recipients: [recipient],
                    deviceName: senderDeviceName,
                    senderRecipientHandle: senderRecipientHandle,
                    files: outgoing,
                    out: transport,
                    onProgress: onProgress
                )
                completion(.success(()))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Receive one session over an already-accepted `connection`, decrypting with our identity and
    /// writing files into `saveDirectory`.
    public static func receive(
        on connection: NWConnection,
        identitySecretKey: String,
        saveDirectory: URL,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil,
        completion: @escaping @Sendable (Result<ReceiveSummary, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let identity = try X25519Identity(ageIdentity: identitySecretKey)
                let transport = NWConnectionTransport(connection: connection)
                defer { transport.cancel() }  // runs even if start() throws, so the connection never leaks
                try transport.start()

                let sink = DiskFileSink(directory: saveDirectory)
                let result = try Session.receive(identity: identity, input: transport, sink: sink, onProgress: onProgress)
                let summary = ReceiveSummary(
                    senderName: result.senderName,
                    senderHandle: result.senderHandle,
                    files: sink.written
                )
                completion(.success(summary))
            } catch {
                completion(.failure(error))
            }
        }
    }
}

/// A FileSink that writes each received file into a directory, sanitising the name and de-duping
/// collisions with a numeric suffix.
final class DiskFileSink: FileSink {

    private let directory: URL
    private(set) var written: [TransferRunner.ReceivedFileInfo] = []

    init(directory: URL) {
        self.directory = directory
    }

    func makeDestinationURL(for entry: FileEntry) throws -> URL {
        let fm = FileManager.default

        // Ensure the target directory exists (it normally does: Documents). Only create it if missing.
        var isDirectory: ObjCBool = false
        if !fm.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } else if !isDirectory.boolValue {
            try? fm.removeItem(at: directory)
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        return uniqueURL(for: FileNames.sanitize(entry.name), in: directory)
    }

    func didReceive(_ entry: FileEntry, at url: URL) throws {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? entry.size
        written.append(.init(name: url.lastPathComponent, url: url, size: size))
    }

    private func uniqueURL(for name: String, in dir: URL) -> URL {
        let manager = FileManager.default
        var candidate = dir.appendingPathComponent(name)
        if !manager.fileExists(atPath: candidate.path) { return candidate }

        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var index = 1
        repeat {
            let suffix = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
            candidate = dir.appendingPathComponent(suffix)
            index += 1
        } while manager.fileExists(atPath: candidate.path)
        return candidate
    }
}
