//
//  ImportKeyStore.swift
//  OpenCookbook
//
//  The one place that reads and writes recipe-import API keys
//

import CryptoKit
import Foundation

/// The person's list of import keys and which one imports use.
@MainActor
protocol ImportKeyStoring {
    /// Every key in the list, oldest first.
    func entries() -> [ImportKeyEntry]
    /// The key imports use, if one is selected.
    func selectedEntry() -> ImportKeyEntry?
    /// The secret for the selected key.
    func readSelectedKey() throws(KeychainService.KeychainError) -> String?
    /// The list entry for this key, if it's already in the list.
    func entry(matching key: String) -> ImportKeyEntry?
    /// Adds the key and selects it. If the key is already listed, updates its
    /// source (for example, who shared it) and selects it instead.
    @discardableResult
    func add(_ key: String, source: ImportKeyEntry.Source) throws(KeychainService.KeychainError) -> ImportKeyEntry
    /// Makes this key the one imports use. Unknown IDs are ignored.
    func select(id: UUID)
    /// Removes the key. If it was selected, the newest remaining own key is
    /// selected, or none: a shared key is never selected without the person choosing it.
    func remove(id: UUID) throws(KeychainService.KeychainError)
}

/// Where key secrets are kept. The app uses the Keychain; previews and tests use memory.
@MainActor
protocol SecretStorage {
    func read(account: String) throws(KeychainService.KeychainError) -> String?
    func save(account: String, value: String) throws(KeychainService.KeychainError)
    func delete(account: String) throws(KeychainService.KeychainError)
}

/// The UserDefaults calls ImportKeyStore needs, so tests can keep them in memory.
protocol DataDefaults {
    func data(forKey defaultName: String) -> Data?
    func set(_ value: Any?, forKey defaultName: String)
    func removeObject(forKey defaultName: String)
}

extension UserDefaults: DataDefaults {}

struct KeychainSecretStorage: SecretStorage {
    func read(account: String) throws(KeychainService.KeychainError) -> String? {
        try KeychainService.read(key: account)
    }

    func save(account: String, value: String) throws(KeychainService.KeychainError) {
        try KeychainService.save(key: account, value: value)
    }

    func delete(account: String) throws(KeychainService.KeychainError) {
        try KeychainService.delete(key: account)
    }
}

@MainActor
struct ImportKeyStore: ImportKeyStoring {
    /// The single key the app stored before the list existed.
    static let legacyKeychainAccount = "anthropic-api-key"
    /// Who shared the legacy key, if anyone.
    static let legacyRecordDefaultsKey = "sharedKeyRecord"
    static let listDefaultsKey = "importKeys"
    static let accountPrefix = "import-key."

    let secrets: any SecretStorage
    let defaults: any DataDefaults

    init(secrets: any SecretStorage = KeychainSecretStorage(), defaults: any DataDefaults = UserDefaults.standard) {
        self.secrets = secrets
        self.defaults = defaults
    }

    static func account(for id: UUID) -> String {
        accountPrefix + id.uuidString
    }

    // MARK: - Reading

    func entries() -> [ImportKeyEntry] {
        loadList().entries
    }

    func selectedEntry() -> ImportKeyEntry? {
        let list = loadList()
        return list.entries.first { $0.id == list.selectedID }
    }

    func readSelectedKey() throws(KeychainService.KeychainError) -> String? {
        guard let entry = selectedEntry() else { return nil }
        return try secrets.read(account: Self.account(for: entry.id))
    }

    func entry(matching key: String) -> ImportKeyEntry? {
        let fingerprint = Self.fingerprint(of: key)
        return entries().first { $0.fingerprint == fingerprint }
    }

    // MARK: - Writing

    @discardableResult
    func add(_ key: String, source: ImportKeyEntry.Source) throws(KeychainService.KeychainError) -> ImportKeyEntry {
        var list = loadList()
        let fingerprint = Self.fingerprint(of: key)

        if let index = list.entries.firstIndex(where: { $0.fingerprint == fingerprint }) {
            list.entries[index].source = source
            list.selectedID = list.entries[index].id
            saveList(list)
            return list.entries[index]
        }

        let entry = ImportKeyEntry(
            id: UUID(),
            source: source,
            fingerprint: fingerprint,
            maskedKey: APIKeyFormat.masked(key),
            addedAt: Date()
        )
        // Keychain first: if the app stops before the list is saved, the item is
        // unlisted and never used, rather than a listed entry with no key.
        try secrets.save(account: Self.account(for: entry.id), value: key)
        list.entries.append(entry)
        list.selectedID = entry.id
        saveList(list)
        return entry
    }

    func select(id: UUID) {
        var list = loadList()
        guard list.entries.contains(where: { $0.id == id }) else { return }
        list.selectedID = id
        saveList(list)
    }

    func remove(id: UUID) throws(KeychainService.KeychainError) {
        var list = loadList()
        guard list.entries.contains(where: { $0.id == id }) else { return }
        list.entries.removeAll { $0.id == id }
        if list.selectedID == id {
            list.selectedID = list.entries
                .filter { $0.source == .own }
                .max { $0.addedAt < $1.addedAt }?
                .id
        }
        // List first: a failed delete leaves an unlisted item, never a listed entry without a key.
        saveList(list)
        try secrets.delete(account: Self.account(for: id))
    }

    // MARK: - List storage

    private func loadList() -> ImportKeyList {
        guard let data = defaults.data(forKey: Self.listDefaultsKey) else {
            return migrateLegacyKey()
        }
        guard var list = try? JSONDecoder().decode(ImportKeyList.self, from: data) else {
            return ImportKeyList()
        }

        // Drop entries whose Keychain item is gone (for example, restored to a new
        // device without the Keychain). Read errors keep the entry: the Keychain
        // can be briefly unavailable, and losing the entry would lose the key.
        let present = list.entries.filter { !isMissing($0) }
        if present != list.entries {
            list.entries = present
            if !present.contains(where: { $0.id == list.selectedID }) {
                list.selectedID = nil
            }
            saveList(list)
        }
        return list
    }

    /// True only when the Keychain answered and the item isn't there (or is empty).
    private func isMissing(_ entry: ImportKeyEntry) -> Bool {
        do {
            return (try secrets.read(account: Self.account(for: entry.id)) ?? "").isEmpty
        } catch {
            return false
        }
    }

    private func saveList(_ list: ImportKeyList) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: Self.listDefaultsKey)
        }
    }

    // MARK: - Migration

    /// Moves the key stored before the list existed into the list, once.
    /// Returns the list it saved, or an empty list to try again next time if the
    /// legacy key couldn't be read.
    private func migrateLegacyKey() -> ImportKeyList {
        let legacyKey: String?
        do {
            legacyKey = try secrets.read(account: Self.legacyKeychainAccount)
        } catch {
            return ImportKeyList()
        }

        guard let legacyKey, !legacyKey.isEmpty else {
            saveList(ImportKeyList())
            defaults.removeObject(forKey: Self.legacyRecordDefaultsKey)
            return ImportKeyList()
        }

        let fingerprint = Self.fingerprint(of: legacyKey)
        var source = ImportKeyEntry.Source.own
        if let data = defaults.data(forKey: Self.legacyRecordDefaultsKey),
           let record = try? JSONDecoder().decode(SharedKeyRecord.self, from: data),
           record.keyFingerprint == fingerprint {
            source = .shared(from: record.from)
        }

        let entry = ImportKeyEntry(
            id: UUID(),
            source: source,
            fingerprint: fingerprint,
            maskedKey: APIKeyFormat.masked(legacyKey),
            addedAt: Date()
        )
        do {
            try secrets.save(account: Self.account(for: entry.id), value: legacyKey)
        } catch {
            return ImportKeyList()
        }

        let list = ImportKeyList(entries: [entry], selectedID: entry.id)
        saveList(list)
        // The list now owns the key; the old copy is no longer read.
        try? secrets.delete(account: Self.legacyKeychainAccount)
        defaults.removeObject(forKey: Self.legacyRecordDefaultsKey)
        return list
    }

    /// Lowercase hex SHA-256 of the key's UTF-8 bytes.
    nonisolated static func fingerprint(of key: String) -> String {
        SHA256.hash(data: Data(key.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
