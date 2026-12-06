//
//  ImportKeyStoreTests.swift
//  OpenCookbookTests
//
//  Tests for ImportKeyStore: the key list, selection, syncing, and moving keys from earlier builds
//

import Foundation
import Testing
@testable import OpenCookbook

@MainActor
@Suite("ImportKeyStore Tests")
struct ImportKeyStoreTests {
    let vault = InMemoryKeyVault()
    let localSecrets = InMemorySecretStorage()
    let defaults = InMemoryDefaults()
    var store: ImportKeyStore { ImportKeyStore(vault: vault, localSecrets: localSecrets, defaults: defaults) }

    static let keyA = APIKeyFormatTests.fakeKey(suffix: "AAAA")
    static let keyB = APIKeyFormatTests.fakeKey(suffix: "BBBB")
    static let keyC = APIKeyFormatTests.fakeKey(suffix: "CCCC")

    // MARK: - Adding

    @Test("An empty store has no keys and nothing selected")
    func emptyStore() throws {
        #expect(store.entries().isEmpty)
        #expect(store.selectedEntry() == nil)
        #expect(try store.readSelectedKey() == nil)
    }

    @Test("Adding a key lists it, selects it, and keeps the secret out of its details")
    func addSelects() throws {
        let entry = try store.add(Self.keyA, source: .own)

        #expect(store.entries() == [entry])
        #expect(store.selectedEntry() == entry)
        #expect(try store.readSelectedKey() == Self.keyA)
        #expect(entry.maskedKey == APIKeyFormat.masked(Self.keyA))
        #expect(entry.fingerprint == ImportKeyStore.fingerprint(of: Self.keyA))
        #expect(vault.secrets[entry.id] == Self.keyA)

        let details = try #require(vault.details[entry.id])
        let text = try #require(String(data: details, encoding: .utf8))
        #expect(!text.contains(Self.keyA))
    }

    @Test("Adding a shared key keeps the person's own key in the list")
    func sharedDoesNotReplace() throws {
        let own = try store.add(Self.keyA, source: .own)
        let shared = try store.add(Self.keyB, source: .shared(from: "David"))

        #expect(store.entries().map(\.id) == [own.id, shared.id])
        #expect(store.selectedEntry()?.id == shared.id)
        #expect(try store.readSelectedKey() == Self.keyB)
    }

    @Test("Adding a listed shared key updates who shared it and selects it without a second copy")
    func addDuplicate() throws {
        let first = try store.add(Self.keyA, source: .shared(from: "Old Name"))
        try store.add(Self.keyB, source: .own)

        let again = try store.add(Self.keyA, source: .shared(from: "David"))

        #expect(again.id == first.id)
        #expect(again.source == .shared(from: "David"))
        #expect(store.entries().count == 2)
        #expect(store.entry(matching: Self.keyA)?.source == .shared(from: "David"))
        #expect(store.selectedEntry()?.id == first.id)
        #expect(vault.secrets.count == 2)
    }

    @Test("A failed Keychain write adds nothing")
    func addFails() throws {
        try store.add(Self.keyA, source: .own)
        vault.writeError = .saveFailed(-25299)

        #expect(throws: KeychainService.KeychainError.self) {
            try store.add(Self.keyB, source: .own)
        }
        #expect(store.entries().count == 1)
        #expect(try store.readSelectedKey() == Self.keyA)
    }

    @Test("entry(matching:) finds a listed key by its value")
    func entryMatching() throws {
        let entry = try store.add(Self.keyA, source: .own)
        #expect(store.entry(matching: Self.keyA) == entry)
        #expect(store.entry(matching: Self.keyB) == nil)
    }

    // MARK: - Selecting

    @Test("Selecting a listed key switches imports to it")
    func select() throws {
        let a = try store.add(Self.keyA, source: .own)
        try store.add(Self.keyB, source: .shared(from: "David"))

        store.select(id: a.id)

        #expect(store.selectedEntry()?.id == a.id)
        #expect(try store.readSelectedKey() == Self.keyA)
    }

    @Test("Selecting an unknown ID changes nothing")
    func selectUnknown() throws {
        let a = try store.add(Self.keyA, source: .own)
        store.select(id: UUID())
        #expect(store.selectedEntry()?.id == a.id)
    }

    // MARK: - Removing

    @Test("Removing a key that isn't selected keeps the selection")
    func removeUnselected() throws {
        let a = try store.add(Self.keyA, source: .own)
        let b = try store.add(Self.keyB, source: .own)
        store.select(id: a.id)

        store.remove(id: b.id)

        #expect(store.entries().map(\.id) == [a.id])
        #expect(store.selectedEntry()?.id == a.id)
        #expect(vault.secrets[b.id] == nil)
    }

    @Test("Removing the selected key selects the newest own key")
    func removeSelectedFallsBackToOwn() throws {
        try store.add(Self.keyA, source: .own)
        let newestOwn = try store.add(Self.keyB, source: .own)
        let shared = try store.add(Self.keyC, source: .shared(from: "David"))

        store.remove(id: shared.id)

        #expect(store.selectedEntry()?.id == newestOwn.id)
    }

    @Test("Removing the selected key never selects a shared key")
    func removeSelectedSkipsShared() throws {
        try store.add(Self.keyA, source: .shared(from: "David"))
        let own = try store.add(Self.keyB, source: .own)

        store.remove(id: own.id)

        #expect(store.entries().count == 1)
        #expect(store.selectedEntry() == nil)
        #expect(try store.readSelectedKey() == nil)
    }

    @Test("A key the Keychain won't delete stays listed, but is no longer selected")
    func removeDeleteFails() throws {
        let a = try store.add(Self.keyA, source: .own)
        vault.deleteError = .deleteFailed(-1)

        store.remove(id: a.id)

        #expect(store.entries() == [a])
        #expect(store.selectedEntry() == nil)
    }

    // MARK: - Own and shared

    @Test("Adding a listed own key as shared keeps it the person's own")
    func ownNeverBecomesShared() throws {
        let own = try store.add(Self.keyA, source: .own)
        try store.add(Self.keyB, source: .own)

        let again = try store.add(Self.keyA, source: .shared(from: "David"))

        #expect(again.id == own.id)
        #expect(again.source == .own)
        #expect(store.selectedEntry()?.id == own.id)
    }

    @Test("Adding a listed shared key as own keeps it shared")
    func sharedNeverBecomesOwn() throws {
        let shared = try store.add(Self.keyA, source: .shared(from: "David"))
        let again = try store.add(Self.keyA, source: .own)
        #expect(again.id == shared.id)
        #expect(again.source == .shared(from: "David"))
    }

    @Test("updateSharer renames a shared key without changing the selection")
    func updateSharer() throws {
        let shared = try store.add(Self.keyA, source: .shared(from: "Old Name"))
        let own = try store.add(Self.keyB, source: .own)

        store.updateSharer(id: shared.id, from: "David")
        store.updateSharer(id: own.id, from: "Someone")

        #expect(store.entry(matching: Self.keyA)?.source == .shared(from: "David"))
        #expect(store.entry(matching: Self.keyB)?.source == .own)
        #expect(store.selectedEntry()?.id == own.id)
    }

    // MARK: - Syncing

    /// Another device on the same Apple Account: the same vault, its own defaults.
    func otherDevice() -> ImportKeyStore {
        ImportKeyStore(vault: vault, localSecrets: InMemorySecretStorage(), defaults: InMemoryDefaults())
    }

    @Test("A key added on one device is listed and selected on the others")
    func addedKeyReachesOtherDevice() throws {
        let shared = try store.add(Self.keyA, source: .shared(from: "David"))

        let other = otherDevice()
        #expect(other.entries() == [shared])
        #expect(other.selectedEntry() == shared)
        #expect(try other.readSelectedKey() == Self.keyA)
    }

    @Test("A key removed on one device is gone from the others")
    func removedKeyLeavesOtherDevice() throws {
        let entry = try store.add(Self.keyA, source: .own)
        otherDevice().remove(id: entry.id)

        #expect(store.entries().isEmpty)
        #expect(store.selectedEntry() == nil)
    }

    @Test("The same key added on two devices before they synced is listed once, keeping the older copy")
    func duplicatesFromTwoDevices() throws {
        let older = ImportKeyEntry(id: UUID(), source: .own, fingerprint: ImportKeyStore.fingerprint(of: Self.keyA),
                                   maskedKey: APIKeyFormat.masked(Self.keyA), addedAt: Date(timeIntervalSince1970: 100))
        let newer = ImportKeyEntry(id: UUID(), source: .shared(from: "David"), fingerprint: older.fingerprint,
                                   maskedKey: older.maskedKey, addedAt: Date(timeIntervalSince1970: 200))
        for entry in [older, newer] {
            try vault.add(id: entry.id, secret: Self.keyA, details: JSONEncoder().encode(entry))
        }
        vault.selected = newer.id
        defaults.set(true, forKey: ImportKeyStore.movedToVaultDefaultsKey)

        #expect(store.entries() == [older])
        #expect(store.selectedEntry() == older)
        #expect(vault.secrets[newer.id] == nil)
    }

    @Test("An item whose details can't be read is skipped")
    func unreadableDetails() throws {
        let entry = try store.add(Self.keyA, source: .own)
        vault.details[UUID()] = Data("not json".utf8)

        #expect(store.entries() == [entry])
    }

    @Test("A Keychain that can't be listed reads as no keys")
    func listFails() throws {
        try store.add(Self.keyA, source: .own)
        vault.listError = .readFailed(-25308)

        #expect(store.entries().isEmpty)
        #expect(try store.readSelectedKey() == nil)
    }

    // MARK: - Moving keys from earlier builds

    func seedLegacy(key: String, sharedFrom: String?? = nil, fingerprintKey: String? = nil) throws {
        localSecrets.items[ImportKeyStore.legacyKeychainAccount] = key
        if case .some(let from) = sharedFrom {
            let record = SharedKeyRecord(
                from: from,
                keyFingerprint: ImportKeyStore.fingerprint(of: fingerprintKey ?? key),
                addedAt: Date()
            )
            defaults.set(try JSONEncoder().encode(record), forKey: ImportKeyStore.legacyRecordDefaultsKey)
        }
    }

    /// A list as earlier builds kept it on this device, with each key in its own Keychain item.
    @discardableResult
    func seedLocalList(
        _ keys: [(key: String, source: ImportKeyEntry.Source)],
        selectedIndex: Int?,
        legacyMigrated: Bool = true
    ) throws -> [ImportKeyEntry] {
        let entries = keys.enumerated().map { index, item in
            ImportKeyEntry(id: UUID(), source: item.source, fingerprint: ImportKeyStore.fingerprint(of: item.key),
                           maskedKey: APIKeyFormat.masked(item.key), addedAt: Date(timeIntervalSince1970: Double(index)))
        }
        for (entry, item) in zip(entries, keys) {
            localSecrets.items[ImportKeyStore.account(for: entry.id)] = item.key
        }
        let list = ImportKeyList(entries: entries, selectedID: selectedIndex.map { entries[$0].id },
                                 legacyMigrated: legacyMigrated)
        defaults.set(try JSONEncoder().encode(list), forKey: ImportKeyStore.listDefaultsKey)
        return entries
    }

    @Test("A device-only list moves into the vault with its names, dates, and selection")
    func moveList() throws {
        let entries = try seedLocalList([(Self.keyA, .own), (Self.keyB, .shared(from: "David"))], selectedIndex: 0)

        #expect(store.entries() == entries)
        #expect(store.selectedEntry() == entries[0])
        #expect(try store.readSelectedKey() == Self.keyA)
        #expect(localSecrets.items.isEmpty)
        #expect(defaults.data(forKey: ImportKeyStore.listDefaultsKey) == nil)
        #expect(defaults.bool(forKey: ImportKeyStore.movedToVaultDefaultsKey))
    }

    @Test("Moving keeps a selection already made on another device and skips keys already there")
    func moveIntoSyncedVault() throws {
        let fromOtherDevice = try otherDevice().add(Self.keyC, source: .own)
        _ = try otherDevice().add(Self.keyA, source: .own)
        otherDevice().select(id: fromOtherDevice.id)
        let local = try seedLocalList([(Self.keyA, .own), (Self.keyB, .own)], selectedIndex: 1)

        let fingerprints = store.entries().map(\.fingerprint)

        #expect(fingerprints.count == 3)
        #expect(Set(fingerprints) == Set([Self.keyA, Self.keyB, Self.keyC].map(ImportKeyStore.fingerprint(of:))))
        #expect(store.selectedEntry()?.id == fromOtherDevice.id)
        #expect(store.entries().contains(local[1]))
    }

    @Test("A legacy key becomes the selected own key and the old copy is removed")
    func migrateOwn() throws {
        try seedLegacy(key: Self.keyA)

        let entries = store.entries()

        #expect(entries.count == 1)
        #expect(entries.first?.source == .own)
        #expect(store.selectedEntry()?.id == entries.first?.id)
        #expect(try store.readSelectedKey() == Self.keyA)
        #expect(localSecrets.items[ImportKeyStore.legacyKeychainAccount] == nil)
    }

    @Test("A legacy shared key keeps who shared it")
    func migrateShared() throws {
        try seedLegacy(key: Self.keyA, sharedFrom: .some("David"))

        #expect(store.selectedEntry()?.source == .shared(from: "David"))
        #expect(defaults.data(forKey: ImportKeyStore.legacyRecordDefaultsKey) == nil)
    }

    @Test("A legacy record for a different key is ignored")
    func migrateMismatchedRecord() throws {
        try seedLegacy(key: Self.keyA, sharedFrom: .some("David"), fingerprintKey: Self.keyB)
        #expect(store.selectedEntry()?.source == .own)
    }

    @Test("Moving runs once")
    func migrateOnce() throws {
        try seedLegacy(key: Self.keyA)
        let first = store.entries()

        // A legacy item appearing later (an old build writing it) is not moved again.
        localSecrets.items[ImportKeyStore.legacyKeychainAccount] = Self.keyB

        #expect(store.entries() == first)
    }

    @Test("With nothing to move, the move is marked done")
    func migrateNothing() {
        #expect(store.entries().isEmpty)
        #expect(defaults.bool(forKey: ImportKeyStore.movedToVaultDefaultsKey))
    }

    @Test("A legacy key that can't be read is moved later, even after another key was added")
    func migrateRetriesAfterAdd() throws {
        try seedLegacy(key: Self.keyA)
        localSecrets.readError = .readFailed(-25308)
        #expect(store.selectedEntry() == nil)

        // The Keychain is readable again by the time the person adds a key.
        localSecrets.readError = nil
        let added = try store.add(Self.keyB, source: .own)

        let entries = store.entries()
        #expect(entries.count == 2)
        #expect(Set(entries.map(\.fingerprint)) == [
            ImportKeyStore.fingerprint(of: Self.keyA),
            ImportKeyStore.fingerprint(of: Self.keyB)
        ])
        #expect(store.selectedEntry()?.id == added.id)
        #expect(localSecrets.items[ImportKeyStore.legacyKeychainAccount] == nil)
    }

    @Test("Keys that can't be copied stay on the device and are tried again")
    func migrateRetriesAfterSaveFailure() throws {
        try seedLocalList([(Self.keyA, .own)], selectedIndex: 0)
        vault.writeError = .saveFailed(-1)
        #expect(store.entries().isEmpty)
        #expect(localSecrets.items.count == 1)
        #expect(!defaults.bool(forKey: ImportKeyStore.movedToVaultDefaultsKey))

        vault.writeError = nil
        #expect(try store.readSelectedKey() == Self.keyA)
        #expect(localSecrets.items.isEmpty)
    }

    @Test("A legacy key saved with spaces around it is trimmed")
    func migrateTrims() throws {
        try seedLegacy(key: "  \(Self.keyA)\n")

        #expect(try store.readSelectedKey() == Self.keyA)
        #expect(store.entry(matching: Self.keyA) != nil)
    }

    @Test("A legacy key the list never took in moves too, without replacing the list's selection")
    func migrateListAndLegacy() throws {
        let entries = try seedLocalList([(Self.keyB, .own)], selectedIndex: 0, legacyMigrated: false)
        try seedLegacy(key: Self.keyA)

        #expect(store.entries().count == 2)
        #expect(store.selectedEntry() == entries[0])
        #expect(localSecrets.items.isEmpty)
    }

    @Test("A legacy key already in the list isn't added twice")
    func migrateAlreadyListed() throws {
        let entries = try seedLocalList([(Self.keyA, .own)], selectedIndex: 0, legacyMigrated: false)
        try seedLegacy(key: Self.keyA)

        #expect(store.entries() == entries)
        #expect(localSecrets.items.isEmpty)
    }

    @Test("A list that already took in the legacy key ignores a legacy item")
    func migrateSkipsMovedLegacy() throws {
        let entries = try seedLocalList([(Self.keyB, .own)], selectedIndex: 0, legacyMigrated: true)
        try seedLegacy(key: Self.keyA)

        #expect(store.entries() == entries)
    }

    @Test("A list saved before the migrated flag existed reads as not migrated")
    func oldListDecodes() throws {
        let list = try JSONDecoder().decode(ImportKeyList.self, from: Data(#"{"entries":[]}"#.utf8))
        #expect(list.entries.isEmpty)
        #expect(!list.legacyMigrated)
    }

    // MARK: - Keychain

    @Test("Fingerprint is lowercase hex SHA-256")
    func fingerprint() {
        // SHA-256("abc") from FIPS 180-2
        #expect(ImportKeyStore.fingerprint(of: "abc")
            == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test("Keys round-trip through the real iCloud Keychain vault")
    func realKeychain() throws {
        // Skips moving keys, so the test never touches a real legacy key.
        defaults.set(true, forKey: ImportKeyStore.movedToVaultDefaultsKey)
        let realVault = SyncedKeychainVault()
        let previousSelection = try realVault.selectedID()
        defer { try? realVault.setSelectedID(previousSelection) }
        let realStore = ImportKeyStore(vault: realVault, localSecrets: localSecrets, defaults: defaults)

        let key = APIKeyFormatTests.fakeKey(suffix: "REAL")
        let entry = try realStore.add(key, source: .shared(from: "David"))
        defer { try? realVault.delete(id: entry.id) }

        #expect(try realStore.readSelectedKey() == key)
        #expect(realStore.entry(matching: key) == entry)
        realStore.updateSharer(id: entry.id, from: "Dana")
        #expect(realStore.entry(matching: key)?.source == .shared(from: "Dana"))

        realStore.remove(id: entry.id)
        #expect(try realVault.secret(for: entry.id) == nil)
    }
}
