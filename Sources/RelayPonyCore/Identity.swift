//
//  Identity.swift
//  RelayPonyKit
//
//  This device's age identity: generated once on first launch and persisted so that peers' pins
//  of it stay valid across launches. The secret is held behind an IdentityStore so the lifecycle
//  logic is testable against an in-memory store, while the device uses the Keychain-backed store.
//

import Foundation
import AgePonyCore

/// Persists this device's age secret key (the `AGE-SECRET-KEY-1...` string). Implementations
/// decide where it lives; the only secret that ever exists is this one string.
public protocol IdentityStore: AnyObject {
    func loadSecret() throws -> String?
    func saveSecret(_ secret: String) throws
    func clear() throws
}

/// In-memory IdentityStore: the reference implementation and the one used in tests.
public final class InMemoryIdentityStore: IdentityStore {
    private var secret: String?
    public init(secret: String? = nil) { self.secret = secret }
    public func loadSecret() throws -> String? { secret }
    public func saveSecret(_ secret: String) throws { self.secret = secret }
    public func clear() throws { secret = nil }
}

/// A loaded device identity: the age identity plus its recipient handle (the `age1...` string
/// that is this device's address).
public struct LoadedIdentity {
    public let identity: X25519Identity
    public let recipientHandle: String
    public init(identity: X25519Identity, recipientHandle: String) {
        self.identity = identity
        self.recipientHandle = recipientHandle
    }
}

public enum DeviceIdentity {

    /// Return the stored identity, or generate, persist, and return a new one on first run. If the
    /// stored secret is present but unparseable, a fresh identity is generated and replaces it.
    public static func loadOrCreate(store: IdentityStore) throws -> LoadedIdentity {
        if let secret = try store.loadSecret(),
           let existing = try? X25519Identity(ageIdentity: secret) {
            return LoadedIdentity(identity: existing, recipientHandle: existing.ageRecipient)
        }
        let fresh = X25519Identity.generate()
        try store.saveSecret(fresh.ageIdentityString)
        return LoadedIdentity(identity: fresh, recipientHandle: fresh.ageRecipient)
    }
}
