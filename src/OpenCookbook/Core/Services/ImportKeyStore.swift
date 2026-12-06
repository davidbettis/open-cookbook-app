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
    /// Every key in the list, oldest first. Reads the Keychain: call it to show
    /// the list, not from a view's body.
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
    /// choosing it. If the Keychain won't delete it, it stays listed but unselected.
    func remove(id: UUID)
}

/// Where earlier builds kept key secrets, on this device only. Read once to move
/// them into the `KeyVault`. Previews and tests use memory.
@MainActor
protocol SecretStorage {
    func read(account: String) throws(KeychainService.KeychainError) -> String?
    func save(account: String, value: String) throws(KeychainService.KeychainError)
    func delete(account: String) throws(KeychainService.KeychainError)
}

/// The UserDefaults calls ImportKeyStore needs, so tests can keep them in memory.
protocol DataDefaults {
    func data(forKey defaultName: String) -> Data?
    func bool(forKey defaultName: String) -> Bool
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

/// Reads and writes the key list in the `KeyVault`, so the list, the keys, and
/// which one imports use are the same on all the person's devices.
@MainActor
struct ImportKeyStore: ImportKeyStoring {
    /// Where builds before the list kept their single key, on this device.
    static let legacyKeychainAccount = "anthropic-api-key"
    /// Who shared the legacy key, if anyone.
    static let legacyRecordDefaultsKey = "sharedKeyRecord"
    /// The list as builds before iCloud Keychain kept it, on this device.
    static let listDefaultsKey = "importKeys"
    /// Prefix of those builds' Keychain accounts, one per key.
    static let accountPrefix = "import-key."
    /// Set once this device's earlier keys have been moved into the vault.
    static let movedToVaultDefaultsKey = "importKeysMovedToVault"

    let vault: any KeyVault
    let localSecrets: any SecretStorage
    let defaults: any DataDefaults

    init(
        vault: any KeyVault = SyncedKeychainVault(),
        localSecrets: any SecretStorage = KeychainSecretStorage(),
        defaults: any DataDefaults = UserDefaults.standard
    ) {
        self.vault = vault
        self.localSecrets = localSecrets
        self.defaults = defaults
    }

    /// The device-only Keychain account earlier builds used for a key.
    static func account(for id: UUID) -> String {
        accountPrefix + id.uuidString
    }

    // MARK: - Reading

    func entries() -> [ImportKeyEntry] {
        load().entries
    }

    func selectedEntry() -> ImportKeyEntry? {
        let snapshot = load()
        return snapshot.entries.first { $0.id == snapshot.selectedID }
    }

    func readSelectedKey() throws(KeychainService.KeychainError) -> String? {
        guard let entry = selectedEntry() else { return nil }
        return try vault.secret(for: entry.id)
    }

    func entry(matching key: String) -> ImportKeyEntry? {
        let fingerprint = Self.fingerprint(of: key)
        return entries().first { $0.fingerprint == fingerprint }
    }

    // MARK: - Writing

    @discardableResult
    func add(_ key: String, source: ImportKeyEntry.Source) throws(KeychainService.KeychainError) -> ImportKeyEntry {
        let fingerprint = Self.fingerprint(of: key)

        if var existing = load().entries.first(where: { $0.fingerprint == fingerprint }) {
            if existing.isShared, case .shared = source, existing.source != source {
                existing.source = source
                save(details: existing)
            }
            setSelection(existing.id)
            return existing
        }

        let entry = ImportKeyEntry(
            id: UUID(),
            source: source,
            fingerprint: fingerprint,
            maskedKey: APIKeyFormat.masked(key),
            addedAt: Date()
        )
        try vault.add(id: entry.id, secret: key, details: Self.encoded(entry))
        setSelection(entry.id)
        return entry
    }

    func select(id: UUID) {
        guard load().entries.contains(where: { $0.id == id }) else { return }
        setSelection(id)
    }

    func updateSharer(id: UUID, from: String?) {
        guard var entry = load().entries.first(where: { $0.id == id }),
              entry.isShared,
              entry.source != .shared(from: from) else { return }
        entry.source = .shared(from: from)
        save(details: entry)
    }

    func remove(id: UUID) {
        let snapshot = load()
        guard snapshot.entries.contains(where: { $0.id == id }) else { return }
        if snapshot.selectedID == id {
            setSelection(snapshot.entries
                .filter { $0.id != id && $0.source == .own }
                .max { $0.addedAt < $1.addedAt }?
                .id)
        }
        do {
            try vault.delete(id: id)
        } catch {
            logger.error("Couldn't delete a key from the Keychain")
        }
    }

    // MARK: - Vault

    private struct Snapshot {
        var entries: [ImportKeyEntry] = []
        var selectedID: UUID?
    }

    /// The list, oldest first, and the selection. If the same key was added on two
    /// devices before they synced, keeps the older copy and deletes the other.
    private func load() -> Snapshot {
        moveLocalKeysIfNeeded()

        let items: [VaultItem]
        do {
            items = try vault.items()
        } catch {
            logger.error("Couldn't read the key list from the Keychain")
            return Snapshot()
        }

        var snapshot = Snapshot(selectedID: (try? vault.selectedID()) ?? nil)
        var duplicates: [ImportKeyEntry] = []
        for entry in Self.decoded(items) {
            if snapshot.entries.contains(where: { $0.fingerprint == entry.fingerprint }) {
                duplicates.append(entry)
            } else {
                snapshot.entries.append(entry)
            }
        }
        for duplicate in duplicates {
            if snapshot.selectedID == duplicate.id,
               let kept = snapshot.entries.first(where: { $0.fingerprint == duplicate.fingerprint }) {
                snapshot.selectedID = kept.id
                setSelection(kept.id)
            }
            try? vault.delete(id: duplicate.id)
        }
        return snapshot
    }

    /// Entries oldest first. Items whose details can't be read are skipped.
    private static func decoded(_ items: [VaultItem]) -> [ImportKeyEntry] {
        items
            .compactMap { item in
                guard let entry = try? JSONDecoder().decode(ImportKeyEntry.self, from: item.details),
                      entry.id == item.id else { return nil }
                return entry
            }
            .sorted { ($0.addedAt, $0.id.uuidString) < ($1.addedAt, $1.id.uuidString) }
    }

    private static func encoded(_ entry: ImportKeyEntry) throws(KeychainService.KeychainError) -> Data {
        do {
            return try JSONEncoder().encode(entry)
        } catch {
            throw .unexpectedData
        }
    }

    private func save(details entry: ImportKeyEntry) {
        do {
            try vault.updateDetails(id: entry.id, details: Self.encoded(entry))
        } catch {
            logger.error("Couldn't update a key's details in the Keychain")
        }
    }

    private func setSelection(_ id: UUID?) {
        do {
            try vault.setSelectedID(id)
        } catch {
            logger.error("Couldn't save which key imports use")
        }
    }

    // MARK: - Moving keys from earlier builds

    /// Keys an earlier build kept on this device only.
    private struct LocalKeys {
        var keys: [(entry: ImportKeyEntry, secret: String)] = []
        var selectedFingerprint: String?
        /// Every Keychain account to delete once the keys are in the vault.
        var accounts: [String] = []
    }

    /// Moves keys that earlier builds kept on this device into the vault, keeping
    /// their names and dates. A selection already made on another device wins.
    /// If anything can't be read or copied, the local keys stay put and the move
    /// is tried again on the next read.
    private func moveLocalKeysIfNeeded() {
        guard !defaults.bool(forKey: Self.movedToVaultDefaultsKey),
              let local = localKeys() else { return }

        if !local.keys.isEmpty {
            do {
                var idsByFingerprint: [String: UUID] = [:]
                for entry in Self.decoded(try vault.items()) where idsByFingerprint[entry.fingerprint] == nil {
                    idsByFingerprint[entry.fingerprint] = entry.id
                }
                for (entry, secret) in local.keys where idsByFingerprint[entry.fingerprint] == nil {
                    try vault.add(id: entry.id, secret: secret, details: Self.encoded(entry))
                    idsByFingerprint[entry.fingerprint] = entry.id
                }
                if try vault.selectedID() == nil,
                   let fingerprint = local.selectedFingerprint,
                   let id = idsByFingerprint[fingerprint] {
                    try vault.setSelectedID(id)
                }
            } catch {
                logger.error("Couldn't move this device's keys to iCloud Keychain; will try again")
                return
            }
        }

        // The vault has them all, so the local copies are no longer read.
        for account in local.accounts {
            try? localSecrets.delete(account: account)
        }
        defaults.removeObject(forKey: Self.listDefaultsKey)
        defaults.removeObject(forKey: Self.legacyRecordDefaultsKey)
        defaults.set(true, forKey: Self.movedToVaultDefaultsKey)
    }

    /// The keys earlier builds left on this device, or nil if the Keychain couldn't be read.
    private func localKeys() -> LocalKeys? {
        var local = LocalKeys()
        var legacyMoved = false

        // The list from builds that kept several keys on this device.
        if let data = defaults.data(forKey: Self.listDefaultsKey) {
            // An unreadable list is dropped, along with any legacy key it may have replaced.
            let list = (try? JSONDecoder().decode(ImportKeyList.self, from: data)) ?? ImportKeyList(legacyMigrated: true)
            legacyMoved = list.legacyMigrated
            for entry in list.entries {
                let account = Self.account(for: entry.id)
                let secret: String?
                do {
                    secret = try localSecrets.read(account: account)
                } catch {
                    return nil
                }
                local.accounts.append(account)
                guard let secret, !secret.isEmpty else { continue }
                local.keys.append((entry, secret))
                if entry.id == list.selectedID {
                    local.selectedFingerprint = entry.fingerprint
                }
            }
        }

        // The single key from builds before the list.
        guard !legacyMoved else { return local }
        let storedKey: String?
        do {
            storedKey = try localSecrets.read(account: Self.legacyKeychainAccount)
        } catch {
            return nil
        }
        guard let storedKey else { return local }
        local.accounts.append(Self.legacyKeychainAccount)

        // Builds before the list saved typed text without trimming it.
        let key = APIKeyFormat.normalized(storedKey) ?? storedKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let fingerprint = Self.fingerprint(of: key)
        guard !key.isEmpty, !local.keys.contains(where: { $0.entry.fingerprint == fingerprint }) else {
            return local
        }
        let entry = ImportKeyEntry(
            id: UUID(),
            source: legacySource(fingerprint: fingerprint),
            fingerprint: fingerprint,
            maskedKey: APIKeyFormat.masked(key),
            addedAt: Date()
        )
        local.keys.append((entry, key))
        // Keep a selection the person already made; otherwise imports keep using this key.
        if local.selectedFingerprint == nil {
            local.selectedFingerprint = fingerprint
        }
        return local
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
