//
//  ImportKeyStore.swift
//  OpenCookbook
//
//  The one place that reads and writes recipe-import API keys
//

import CryptoKit
import Foundation
import os.log

private let logger = Logger(subsystem: "com.opencookbook", category: "KeySharing")

/// The person's list of import keys and which one imports use.
@MainActor
protocol ImportKeyStoring {
    /// Every key in the list, oldest first. Drops entries whose Keychain item is
    /// gone, so it reads the Keychain once per key: call it to show the list, not
    /// from a view's body.
    func entries() -> [ImportKeyEntry]
    /// The key imports use, if one is selected.
    func selectedEntry() -> ImportKeyEntry?
    /// The secret for the selected key.
    func readSelectedKey() throws(KeychainService.KeychainError) -> String?
    /// The list entry for this key, if it's already in the list.
    func entry(matching key: String) -> ImportKeyEntry?
    /// Adds the key and selects it. If the key is already listed, selects it
    /// instead; a shared key's sharer name is updated, but a key never switches
    /// between being the person's own and being shared.
    @discardableResult
    func add(_ key: String, source: ImportKeyEntry.Source) throws(KeychainService.KeychainError) -> ImportKeyEntry
    /// Makes this key the one imports use. Unknown IDs are ignored.
    func select(id: UUID)
    /// Updates who shared a listed shared key, without changing the selection.
    /// Does nothing for the person's own keys.
    func updateSharer(id: UUID, from: String?)
    /// Removes the key from the list. If it was selected, the newest remaining own
    /// key is selected, or none: a shared key is never selected without the person
    /// choosing it. If the Keychain item can't be deleted, it's left unlisted and unused.
    func remove(id: UUID)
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
        loadList(dropMissingSecrets: true).entries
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
        return loadList().entries.first { $0.fingerprint == fingerprint }
    }

    // MARK: - Writing

    @discardableResult
    func add(_ key: String, source: ImportKeyEntry.Source) throws(KeychainService.KeychainError) -> ImportKeyEntry {
        var list = loadList()
        let fingerprint = Self.fingerprint(of: key)

        if let index = list.entries.firstIndex(where: { $0.fingerprint == fingerprint }) {
            if list.entries[index].isShared, case .shared = source {
                list.entries[index].source = source
            }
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

    func updateSharer(id: UUID, from: String?) {
        var list = loadList()
        guard let index = list.entries.firstIndex(where: { $0.id == id }),
              list.entries[index].isShared,
              list.entries[index].source != .shared(from: from) else { return }
        list.entries[index].source = .shared(from: from)
        saveList(list)
    }

    func remove(id: UUID) {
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
        do {
            try secrets.delete(account: Self.account(for: id))
        } catch {
            logger.error("Removed a key from the list but couldn't delete its Keychain item")
        }
    }

    // MARK: - List storage

    /// The stored list, after moving in the legacy key if that hasn't happened yet.
    /// With `dropMissingSecrets`, also drops entries whose Keychain item is gone.
    private func loadList(dropMissingSecrets: Bool = false) -> ImportKeyList {
        var list = storedList()
        if !list.legacyMigrated {
            list = migrateLegacyKey(into: list)
        }
        guard dropMissingSecrets else { return list }

        // For example, restored to a new device without the Keychain. Read errors
        // keep the entry: the Keychain can be briefly unavailable, and losing the
        // entry would lose the key.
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

    private func storedList() -> ImportKeyList {
        guard let data = defaults.data(forKey: Self.listDefaultsKey) else { return ImportKeyList() }
        guard let list = try? JSONDecoder().decode(ImportKeyList.self, from: data) else {
            // Unreadable list: start over, but don't move a legacy key into it again.
            return ImportKeyList(legacyMigrated: true)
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

    /// Moves the key stored before the list existed into `list`. If the legacy key
    /// can't be read or copied, returns `list` unchanged and unsaved, so the move
    /// is tried again on the next read (including the one inside `add`).
    private func migrateLegacyKey(into list: ImportKeyList) -> ImportKeyList {
        var list = list
        let storedKey: String?
        do {
            storedKey = try secrets.read(account: Self.legacyKeychainAccount)
        } catch {
            return list
        }

        // Builds before the list saved typed text without trimming it.
        let legacyKey = storedKey.flatMap { APIKeyFormat.normalized($0) }
            ?? storedKey?.trimmingCharacters(in: .whitespacesAndNewlines)

        if let legacyKey, !legacyKey.isEmpty {
            let fingerprint = Self.fingerprint(of: legacyKey)
            if !list.entries.contains(where: { $0.fingerprint == fingerprint }) {
                let entry = ImportKeyEntry(
                    id: UUID(),
                    source: legacySource(fingerprint: fingerprint),
                    fingerprint: fingerprint,
                    maskedKey: APIKeyFormat.masked(legacyKey),
                    addedAt: Date()
                )
                do {
                    try secrets.save(account: Self.account(for: entry.id), value: legacyKey)
                } catch {
                    return list
                }
                list.entries.append(entry)
                // Keep a selection the person already made; otherwise imports keep using this key.
                if list.selectedID == nil {
                    list.selectedID = entry.id
                }
            }
        }

        list.legacyMigrated = true
        saveList(list)
        // The list now owns the key; the old copy is no longer read.
        if storedKey != nil {
            try? secrets.delete(account: Self.legacyKeychainAccount)
        }
        defaults.removeObject(forKey: Self.legacyRecordDefaultsKey)
        return list
    }

    /// Shared, with the sharer's name, when the legacy record matches the legacy key.
    private func legacySource(fingerprint: String) -> ImportKeyEntry.Source {
        guard let data = defaults.data(forKey: Self.legacyRecordDefaultsKey),
              let record = try? JSONDecoder().decode(SharedKeyRecord.self, from: data),
              record.keyFingerprint == fingerprint else {
            return .own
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
