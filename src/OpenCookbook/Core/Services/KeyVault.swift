//
//  KeyVault.swift
//  OpenCookbook
//
//  Import keys in iCloud Keychain, so a key added on one device reaches the person's others
//

import Foundation
import Security

/// One stored key's details, without the secret.
struct VaultItem: Equatable, Sendable {
    let id: UUID
    /// The JSON-encoded `ImportKeyEntry`.
    var details: Data
}

/// Where import keys live. Each key is a single item holding both the secret and
/// its details, so the two always reach another device together. The app uses
/// iCloud Keychain; previews and tests use memory.
@MainActor
protocol KeyVault {
    /// Every stored key's details. Doesn't read the secrets.
    func items() throws(KeychainService.KeychainError) -> [VaultItem]
    func secret(for id: UUID) throws(KeychainService.KeychainError) -> String?
    func add(id: UUID, secret: String, details: Data) throws(KeychainService.KeychainError)
    func updateDetails(id: UUID, details: Data) throws(KeychainService.KeychainError)
    /// Succeeds when the item is already gone.
    func delete(id: UUID) throws(KeychainService.KeychainError)
    /// The key imports use, on all of the person's devices.
    func selectedID() throws(KeychainService.KeychainError) -> UUID?
    /// Nil clears the selection.
    func setSelectedID(_ id: UUID?) throws(KeychainService.KeychainError)
}

/// Keeps keys in iCloud Keychain. With iCloud Keychain turned off, the items
/// stay on this device and everything else works the same.
struct SyncedKeychainVault: KeyVault {
    static let keyService = "com.opencookbook.import-keys"
    static let selectionService = "com.opencookbook.import-key-selection"
    static let selectionAccount = "selected"

    func items() throws(KeychainService.KeychainError) -> [VaultItem] {
        var query = Self.query(service: Self.keyService)
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        query[kSecReturnAttributes as String] = true
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw .readFailed(status) }
        guard let rows = result as? [[String: Any]] else { throw .unexpectedData }
        return rows.compactMap { row in
            guard let account = row[kSecAttrAccount as String] as? String,
                  let id = UUID(uuidString: account),
                  let details = row[kSecAttrGeneric as String] as? Data else { return nil }
            return VaultItem(id: id, details: details)
        }
    }

    func secret(for id: UUID) throws(KeychainService.KeychainError) -> String? {
        guard let data = try Self.readData(service: Self.keyService, account: id.uuidString) else { return nil }
        guard let secret = String(data: data, encoding: .utf8) else { throw .unexpectedData }
        return secret
    }

    func add(id: UUID, secret: String, details: Data) throws(KeychainService.KeychainError) {
        try Self.write(
            service: Self.keyService,
            account: id.uuidString,
            attributes: [
                kSecValueData as String: Data(secret.utf8),
                kSecAttrGeneric as String: details
            ]
        )
    }

    func updateDetails(id: UUID, details: Data) throws(KeychainService.KeychainError) {
        let query = Self.query(service: Self.keyService, account: id.uuidString)
        let status = SecItemUpdate(query as CFDictionary, [kSecAttrGeneric as String: details] as CFDictionary)
        guard status == errSecSuccess else { throw .saveFailed(status) }
    }

    func delete(id: UUID) throws(KeychainService.KeychainError) {
        try Self.delete(service: Self.keyService, account: id.uuidString)
    }

    func selectedID() throws(KeychainService.KeychainError) -> UUID? {
        guard let data = try Self.readData(service: Self.selectionService, account: Self.selectionAccount) else {
            return nil
        }
        return String(data: data, encoding: .utf8).flatMap(UUID.init(uuidString:))
    }

    func setSelectedID(_ id: UUID?) throws(KeychainService.KeychainError) {
        guard let id else {
            try Self.delete(service: Self.selectionService, account: Self.selectionAccount)
            return
        }
        try Self.write(
            service: Self.selectionService,
            account: Self.selectionAccount,
            attributes: [kSecValueData as String: Data(id.uuidString.utf8)]
        )
    }

    // MARK: - Keychain calls

    private static func query(service: String, account: String? = nil) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: true
        ]
        if let account {
            query[kSecAttrAccount as String] = account
        }
        return query
    }

    private static func readData(service: String, account: String) throws(KeychainService.KeychainError) -> Data? {
        var query = query(service: service, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw .readFailed(status) }
        guard let data = result as? Data else { throw .unexpectedData }
        return data
    }

    /// Updates the item, or adds it if it isn't there.
    private static func write(
        service: String,
        account: String,
        attributes: [String: Any]
    ) throws(KeychainService.KeychainError) {
        let query = query(service: service, account: account)
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            let addQuery = query.merging(attributes) { _, new in new }
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw .saveFailed(addStatus) }
        } else if updateStatus != errSecSuccess {
            throw .saveFailed(updateStatus)
        }
    }

    private static func delete(service: String, account: String) throws(KeychainService.KeychainError) {
        let status = SecItemDelete(query(service: service, account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw .deleteFailed(status)
        }
    }
}
