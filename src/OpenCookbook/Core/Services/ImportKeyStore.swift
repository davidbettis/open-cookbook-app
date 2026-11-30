//
//  ImportKeyStore.swift
//  OpenCookbook
//
//  The one place that reads and writes the recipe-import API key
//

import CryptoKit
import Foundation

/// Storage for the recipe-import API key and, when the key was shared by someone
/// else, a non-secret record of who shared it.
@MainActor
protocol ImportKeyStoring {
    func readKey() throws(KeychainService.KeychainError) -> String?
    /// Saves a key the person entered themselves. Removes any shared-key record.
    func saveKey(_ key: String) throws(KeychainService.KeychainError)
    /// Saves a key shared by someone else and records who shared it.
    func saveSharedKey(_ key: String, from: String?) throws(KeychainService.KeychainError)
    /// Removes the key and any shared-key record.
    func deleteKey() throws(KeychainService.KeychainError)
    /// `.shared` only while the record's fingerprint matches the stored key.
    func sharedKeyStatus() -> SharedKeyStatus
}

@MainActor
struct ImportKeyStore: ImportKeyStoring {
    static let defaultKeychainAccount = "anthropic-api-key"
    static let recordDefaultsKey = "sharedKeyRecord"

    let keychainAccount: String
    let defaults: UserDefaults

    init(keychainAccount: String = ImportKeyStore.defaultKeychainAccount, defaults: UserDefaults = .standard) {
        self.keychainAccount = keychainAccount
        self.defaults = defaults
    }

    func readKey() throws(KeychainService.KeychainError) -> String? {
        try KeychainService.read(key: keychainAccount)
    }

    func saveKey(_ key: String) throws(KeychainService.KeychainError) {
        try KeychainService.save(key: keychainAccount, value: key)
        defaults.removeObject(forKey: Self.recordDefaultsKey)
    }

    func saveSharedKey(_ key: String, from: String?) throws(KeychainService.KeychainError) {
        // Keychain first: if it fails, no record is written. If the app stops between
        // the two writes, the fingerprint check means the status can only read
        // .notShared, never wrongly .shared.
        try KeychainService.save(key: keychainAccount, value: key)

        let record = SharedKeyRecord(from: from, keyFingerprint: Self.fingerprint(of: key), addedAt: Date())
        if let data = try? JSONEncoder().encode(record) {
            defaults.set(data, forKey: Self.recordDefaultsKey)
        } else {
            defaults.removeObject(forKey: Self.recordDefaultsKey)
        }
    }

    func deleteKey() throws(KeychainService.KeychainError) {
        try KeychainService.delete(key: keychainAccount)
        defaults.removeObject(forKey: Self.recordDefaultsKey)
    }

    func sharedKeyStatus() -> SharedKeyStatus {
        guard let data = defaults.data(forKey: Self.recordDefaultsKey),
              let record = try? JSONDecoder().decode(SharedKeyRecord.self, from: data),
              let key = try? readKey(),
              Self.fingerprint(of: key) == record.keyFingerprint else {
            return .notShared
        }
        return .shared(from: record.from)
    }

    /// Lowercase hex SHA-256 of the key's UTF-8 bytes.
    nonisolated static func fingerprint(of key: String) -> String {
        SHA256.hash(data: Data(key.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
