//
//  Manifest.swift
//  RelayPonyKit
//
//  The transfer manifest: the set of files in a transfer, sent encrypted ahead of the file
//  bodies (it travels inside a MANIFEST frame whose payload is age ciphertext, so filenames
//  never appear in plaintext to a network observer).
//
//  The JSON shape must match the Android kotlinx.serialization types field for field:
//    { "files": [ { "name": String, "size": Int64, "mime": String }, ... ] }
//

import Foundation

/// One file in a transfer.
public struct FileEntry: Codable, Equatable {
    public let name: String
    public let size: Int64
    public let mime: String

    public init(name: String, size: Int64, mime: String) {
        self.name = name
        self.size = size
        self.mime = mime
    }
}

/// The set of files in a transfer.
public struct Manifest: Codable, Equatable {
    public let files: [FileEntry]

    public init(files: [FileEntry]) {
        self.files = files
    }

    /// Encode to the UTF-8 JSON bytes that go (encrypted) into the MANIFEST frame.
    public func encodedJSON() throws -> Data {
        try JSONEncoder().encode(self)
    }

    /// Decode from the UTF-8 JSON bytes recovered from a decrypted MANIFEST frame.
    public static func decode(_ json: Data) throws -> Manifest {
        try JSONDecoder().decode(Manifest.self, from: json)
    }
}
