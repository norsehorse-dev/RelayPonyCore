//
//  FileTrustStore.swift
//  RelayPonyKit
//
//  Persistent TrustStore backed by a JSON file in the app container, the iOS analog of the
//  Android SharedPreferences-backed store. Stores only public handles and display names; app
//  sandboxing provides the confidentiality these public values need. Each mutation rewrites the
//  file atomically (last write wins).
//

import Foundation

public final class FileTrustStore: TrustStore {

    private let url: URL
    private var byHandle: [String: PinnedDevice] = [:]
    private var order: [String] = []

    public init(fileURL: URL) throws {
        self.url = fileURL
        try load()
    }

    /// Default location: <ApplicationSupport>/relaypony_trust.json, creating the directory if
    /// needed. On device this is inside the app's private container.
    public static func defaultURL() throws -> URL {
        let dir = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return dir.appendingPathComponent("relaypony_trust.json")
    }

    public func pin(handle: String, name: String, nowMs: Int64) throws {
        guard !handle.isEmpty else { throw TrustStoreError.emptyHandle }
        if byHandle[handle] == nil { order.append(handle) }
        byHandle[handle] = PinnedDevice(recipientHandle: handle, name: name, pinnedAtEpochMs: nowMs)
        try persist()
    }

    public func isPinned(_ handle: String) -> Bool { byHandle[handle] != nil }

    public func get(_ handle: String) -> PinnedDevice? { byHandle[handle] }

    public func all() -> [PinnedDevice] { order.compactMap { byHandle[$0] } }

    public func remove(_ handle: String) throws {
        byHandle[handle] = nil
        order.removeAll { $0 == handle }
        try persist()
    }

    // MARK: - Persistence

    private func load() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let data = try Data(contentsOf: url)
        if data.isEmpty { return }
        let list = try JSONDecoder().decode([PinnedDevice].self, from: data)
        for device in list where byHandle[device.recipientHandle] == nil {
            order.append(device.recipientHandle)
            byHandle[device.recipientHandle] = device
        }
    }

    private func persist() throws {
        let list = order.compactMap { byHandle[$0] }
        do {
            let data = try JSONEncoder().encode(list)
            try data.write(to: url, options: .atomic)
        } catch {
            throw TrustStoreError.persistenceFailed
        }
    }
}
