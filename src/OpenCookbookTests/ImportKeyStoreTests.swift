//
//  ImportKeyStoreTests.swift
//  OpenCookbookTests
//
//  Tests for ImportKeyStore: the key list, selection, and migration from the single key
//

import Foundation
import Testing
@testable import OpenCookbook

@MainActor
@Suite("ImportKeyStore Tests")
struct ImportKeyStoreTests {
    let secrets = InMemorySecretStorage()
    let defaults = InMemoryDefaults()
    var store: ImportKeyStore { ImportKeyStore(secrets: secrets, defaults: defaults) }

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

    @Test("Adding a key lists it, selects it, and keeps the secret out of defaults")
    func addSelects() throws {
        let entry = try store.add(Self.keyA, source: .own)

        #expect(store.entries() == [entry])
        #expect(store.selectedEntry() == entry)
        #expect(try store.readSelectedKey() == Self.keyA)
        #expect(entry.maskedKey == APIKeyFormat.masked(Self.keyA))
        #expect(entry.fingerprint == ImportKeyStore.fingerprint(of: Self.keyA))
        #expect(secrets.items[ImportKeyStore.account(for: entry.id)] == Self.keyA)

        let data = try #require(defaults.data(forKey: ImportKeyStore.listDefaultsKey))
        let text = try #require(String(data: data, encoding: .utf8))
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

    @Test("Adding a listed key updates its source and selects it without a second copy")
    func addDuplicate() throws {
        let first = try store.add(Self.keyA, source: .shared(from: "Old Name"))
        try store.add(Self.keyB, source: .own)
        let writes = secrets.writeCount

        let again = try store.add(Self.keyA, source: .shared(from: "David"))

        #expect(again.id == first.id)
        #expect(again.source == .shared(from: "David"))
        #expect(store.entries().count == 2)
        #expect(store.selectedEntry()?.id == first.id)
        #expect(secrets.writeCount == writes)
    }

    @Test("A failed Keychain write adds nothing")
    func addFails() throws {
        try store.add(Self.keyA, source: .own)
        secrets.writeError = .saveFailed(-25299)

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

        try store.remove(id: b.id)

        #expect(store.entries().map(\.id) == [a.id])
        #expect(store.selectedEntry()?.id == a.id)
        #expect(secrets.items[ImportKeyStore.account(for: b.id)] == nil)
    }

    @Test("Removing the selected key selects the newest own key")
    func removeSelectedFallsBackToOwn() throws {
        try store.add(Self.keyA, source: .own)
        let newestOwn = try store.add(Self.keyB, source: .own)
        let shared = try store.add(Self.keyC, source: .shared(from: "David"))

        try store.remove(id: shared.id)

        #expect(store.selectedEntry()?.id == newestOwn.id)
    }

    @Test("Removing the selected key never selects a shared key")
    func removeSelectedSkipsShared() throws {
        try store.add(Self.keyA, source: .shared(from: "David"))
        let own = try store.add(Self.keyB, source: .own)

        try store.remove(id: own.id)

        #expect(store.entries().count == 1)
        #expect(store.selectedEntry() == nil)
        #expect(try store.readSelectedKey() == nil)
    }

    @Test("A failed Keychain delete still takes the key off the list")
    func removeDeleteFails() throws {
        let a = try store.add(Self.keyA, source: .own)
        secrets.writeError = .deleteFailed(-1)

        #expect(throws: KeychainService.KeychainError.self) {
            try store.remove(id: a.id)
        }
        #expect(store.entries().isEmpty)
        #expect(store.selectedEntry() == nil)
    }

    // MARK: - Damaged storage

    @Test("An entry whose Keychain item is gone is dropped")
    func missingSecretDropped() throws {
        let a = try store.add(Self.keyA, source: .own)
        let b = try store.add(Self.keyB, source: .own)
        secrets.items[ImportKeyStore.account(for: b.id)] = nil

        #expect(store.entries().map(\.id) == [a.id])
        #expect(store.selectedEntry() == nil)
    }

    @Test("A corrupt list reads as empty")
    func corruptList() {
        defaults.set(Data("not json".utf8), forKey: ImportKeyStore.listDefaultsKey)
        #expect(store.entries().isEmpty)
    }

    // MARK: - Migration

    func seedLegacy(key: String, sharedFrom: String?? = nil, fingerprintKey: String? = nil) throws {
        secrets.items[ImportKeyStore.legacyKeychainAccount] = key
        if case .some(let from) = sharedFrom {
            let record = SharedKeyRecord(
                from: from,
                keyFingerprint: ImportKeyStore.fingerprint(of: fingerprintKey ?? key),
                addedAt: Date()
            )
            defaults.set(try JSONEncoder().encode(record), forKey: ImportKeyStore.legacyRecordDefaultsKey)
        }
    }

    @Test("A legacy key becomes the selected own key and the old copy is removed")
    func migrateOwn() throws {
        try seedLegacy(key: Self.keyA)

        let entries = store.entries()

        #expect(entries.count == 1)
        #expect(entries.first?.source == .own)
        #expect(store.selectedEntry()?.id == entries.first?.id)
        #expect(try store.readSelectedKey() == Self.keyA)
        #expect(secrets.items[ImportKeyStore.legacyKeychainAccount] == nil)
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

    @Test("Migration runs once")
    func migrateOnce() throws {
        try seedLegacy(key: Self.keyA)
        let first = store.entries()

        // A legacy item appearing later (an old build writing it) is not migrated again.
        secrets.items[ImportKeyStore.legacyKeychainAccount] = Self.keyB

        #expect(store.entries() == first)
    }

    @Test("With no legacy key, migration leaves an empty list")
    func migrateNothing() {
        #expect(store.entries().isEmpty)
        #expect(defaults.data(forKey: ImportKeyStore.listDefaultsKey) != nil)
    }

    // MARK: - Keychain

    @Test("Fingerprint is lowercase hex SHA-256")
    func fingerprint() {
        // SHA-256("abc") from FIPS 180-2
        #expect(ImportKeyStore.fingerprint(of: "abc")
            == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test("Keys round-trip through the real Keychain")
    func realKeychain() throws {
        // An existing list skips migration, so the test never touches a real legacy key.
        defaults.set(try JSONEncoder().encode(ImportKeyList()), forKey: ImportKeyStore.listDefaultsKey)
        let realStore = ImportKeyStore(secrets: KeychainSecretStorage(), defaults: defaults)
        let entry = try realStore.add(Self.keyA, source: .own)
        defer { try? KeychainService.delete(key: ImportKeyStore.account(for: entry.id)) }

        #expect(try realStore.readSelectedKey() == Self.keyA)
        try realStore.remove(id: entry.id)
        #expect(try KeychainService.read(key: ImportKeyStore.account(for: entry.id)) == nil)
    }
}
