//
//  Trust.swift
//  RelayPonyKit
//
//  The paired-devices trust model, ported from the Android session/pairing layer. The
//  security-critical invariant: trust is keyed on the recipient HANDLE (the public key), never on
//  the display name. A network party can spoof a name freely but cannot produce a handle whose
//  private key it does not hold.
//

import Foundation

/// A device this user has paired with, identified by its recipient handle (public key).
public struct PinnedDevice: Codable, Equatable {
    public let recipientHandle: String
    public let name: String
    public let pinnedAtEpochMs: Int64
    public init(recipientHandle: String, name: String, pinnedAtEpochMs: Int64) {
        self.recipientHandle = recipientHandle
        self.name = name
        self.pinnedAtEpochMs = pinnedAtEpochMs
    }
}

public enum TrustStoreError: Error, Equatable {
    case emptyHandle
    case persistenceFailed
}

/// Store of paired devices, keyed on the recipient handle. Implementations persist (or not) as
/// they see fit; only public values (handle, display name) are ever stored.
public protocol TrustStore: AnyObject {
    func pin(handle: String, name: String, nowMs: Int64) throws
    func isPinned(_ handle: String) -> Bool
    func get(_ handle: String) -> PinnedDevice?
    func all() -> [PinnedDevice]
    func remove(_ handle: String) throws
}

public extension TrustStore {
    /// Pin using the current wall-clock time.
    func pin(handle: String, name: String) throws {
        try pin(handle: handle, name: name, nowMs: currentEpochMs())
    }
}

func currentEpochMs() -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000)
}

/// In-memory TrustStore: the reference implementation and the one used in tests. Preserves
/// insertion order in `all()`, matching the Android LinkedHashMap-backed reference.
public final class InMemoryTrustStore: TrustStore {
    private var byHandle: [String: PinnedDevice] = [:]
    private var order: [String] = []

    public init() {}

    public func pin(handle: String, name: String, nowMs: Int64) throws {
        guard !handle.isEmpty else { throw TrustStoreError.emptyHandle }
        if byHandle[handle] == nil { order.append(handle) }
        byHandle[handle] = PinnedDevice(recipientHandle: handle, name: name, pinnedAtEpochMs: nowMs)
    }

    public func isPinned(_ handle: String) -> Bool { byHandle[handle] != nil }

    public func get(_ handle: String) -> PinnedDevice? { byHandle[handle] }

    public func all() -> [PinnedDevice] { order.compactMap { byHandle[$0] } }

    public func remove(_ handle: String) throws {
        byHandle[handle] = nil
        order.removeAll { $0 == handle }
    }
}

/// Trust state of a discovered peer, used to drive the UI and gate sending.
public enum PeerTrust: Equatable {
    /// Handle is pinned: one-tap send is allowed.
    case pinned
    /// Handle has never been paired: a QR scan is required before sending.
    case unknown
}

/// Pairing decisions, all keyed on the recipient handle. A discovered peer is only one-tap
/// sendable if the exact handle it advertises is already pinned. The QR-scan pin entry point
/// (pinScanned with a QrPayload) arrives with QR pairing in a later phase.
public enum Pairing {
    public static func classify(advertisedHandle: String, store: TrustStore) -> PeerTrust {
        store.isPinned(advertisedHandle) ? .pinned : .unknown
    }

    public static func canSendOneTap(advertisedHandle: String, store: TrustStore) -> Bool {
        store.isPinned(advertisedHandle)
    }

    public static func pin(recipientHandle: String, name: String, store: TrustStore) throws {
        try store.pin(handle: recipientHandle, name: name)
    }
}
