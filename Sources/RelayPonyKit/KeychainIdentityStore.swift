//
//  KeychainIdentityStore.swift
//  RelayPonyKit
//
//  IdentityStore backed by the iOS/macOS Keychain. The age secret key is stored as a generic
//  password item, encrypted at rest by the system keychain, scoped to this device only (it must
//  not migrate to another device, since each device has its own identity). This replaces the
//  Android approach of wrapping the secret with a Keystore AES key and stashing the ciphertext in
//  preferences; the Keychain provides the at-rest encryption directly.
//
//  Not exercised by `swift test` (keychain access from a terminal test process is unreliable); the
//  identity lifecycle is tested against InMemoryIdentityStore, and this thin wrapper is verified on
//  device and in the simulator.
//

import Foundation
import Security

public enum KeychainError: Error, Equatable {
    case unexpectedStatus(OSStatus)
    case dataEncodingFailed
}

public final class KeychainIdentityStore: IdentityStore {

    private let service: String
    private let account: String

    public init(service: String = "com.relaypony.app", account: String = "device-age-identity") {
        self.service = service
        self.account = account
    }

    public func loadSecret() throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError.unexpectedStatus(status) }
        guard let data = item as? Data, let secret = String(data: data, encoding: .utf8) else {
            throw KeychainError.dataEncodingFailed
        }
        return secret
    }

    public func saveSecret(_ secret: String) throws {
        guard let data = secret.data(using: .utf8) else { throw KeychainError.dataEncodingFailed }

        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]

        let updateStatus = SecItemUpdate(match as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        if updateStatus == errSecItemNotFound {
            var addQuery = match
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError.unexpectedStatus(addStatus) }
            return
        }
        throw KeychainError.unexpectedStatus(updateStatus)
    }

    public func clear() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}
