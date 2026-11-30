//
//  ImportKeyStoreTests.swift
//  OpenCookbookTests
//
//  Tests for ImportKeyStore: Keychain storage and the shared-key record
//

import Foundation
import Testing
@testable import OpenCookbook

@MainActor
@Suite("ImportKeyStore Tests")
struct ImportKeyStoreTests {
    let account: String
    let suiteName: String
    let defaults: UserDefaults
    let store: ImportKeyStore

    init() throws {
        let account = "test-import-key-\(UUID().uuidString)"
        let suiteName = "ImportKeyStoreTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        self.account = account
        self.suiteName = suiteName
        self.defaults = defaults
        self.store = ImportKeyStore(keychainAccount: account, defaults: defaults)
    }

    /// Removes this test's Keychain item and defaults suite.
    func cleanUp() {
        try? KeychainService.delete(key: account)
        defaults.removePersistentDomain(forName: suiteName)
    }

    static let keyA = APIKeyFormatTests.fakeKey(suffix: "AAAA")
    static let keyB = APIKeyFormatTests.fakeKey(suffix: "BBBB")

    @Test("Uses the existing Keychain item name by default")
    func defaultAccount() {
        #expect(ImportKeyStore().keychainAccount == "anthropic-api-key")
    }

    @Test("A manually saved key is not shared")
    func manualKey() throws {
        defer { cleanUp() }
        try store.saveKey(Self.keyA)
        #expect(try store.readKey() == Self.keyA)
        #expect(store.sharedKeyStatus() == .notShared)
    }

    @Test("A shared key reports who shared it")
    func sharedKey() throws {
        defer { cleanUp() }
        try store.saveSharedKey(Self.keyA, from: "David")
        #expect(try store.readKey() == Self.keyA)
        #expect(store.sharedKeyStatus() == .shared(from: "David"))
    }

    @Test("A shared key without a name is still shared")
    func sharedKeyWithoutName() throws {
        defer { cleanUp() }
        try store.saveSharedKey(Self.keyA, from: nil)
        #expect(store.sharedKeyStatus() == .shared(from: nil))
    }

    @Test("Saving a key by hand removes the shared record")
    func manualSaveClearsRecord() throws {
        defer { cleanUp() }
        try store.saveSharedKey(Self.keyA, from: "David")
        try store.saveKey(Self.keyB)
        #expect(store.sharedKeyStatus() == .notShared)
        #expect(defaults.data(forKey: ImportKeyStore.recordDefaultsKey) == nil)
    }

    @Test("A key changed outside the store is no longer shared")
    func fingerprintMismatch() throws {
        defer { cleanUp() }
        try store.saveSharedKey(Self.keyA, from: "David")
        try KeychainService.save(key: account, value: Self.keyB)
        #expect(store.sharedKeyStatus() == .notShared)
    }

    @Test("Deleting removes the key and the record")
    func deleteRemovesBoth() throws {
        defer { cleanUp() }
        try store.saveSharedKey(Self.keyA, from: "David")
        try store.deleteKey()
        #expect(try store.readKey() == nil)
        #expect(store.sharedKeyStatus() == .notShared)
        #expect(defaults.data(forKey: ImportKeyStore.recordDefaultsKey) == nil)
    }

    @Test("No key and no record is not shared")
    func emptyStore() throws {
        defer { cleanUp() }
        #expect(try store.readKey() == nil)
        #expect(store.sharedKeyStatus() == .notShared)
    }

    @Test("A corrupt record is ignored")
    func corruptRecord() throws {
        defer { cleanUp() }
        try store.saveKey(Self.keyA)
        defaults.set(Data("not json".utf8), forKey: ImportKeyStore.recordDefaultsKey)
        #expect(store.sharedKeyStatus() == .notShared)
    }

    @Test("Fingerprint is lowercase hex SHA-256")
    func fingerprint() {
        // SHA-256("abc") from FIPS 180-2
        #expect(ImportKeyStore.fingerprint(of: "abc")
            == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test("Record stores the fingerprint, not the key")
    func recordHasNoKey() throws {
        defer { cleanUp() }
        try store.saveSharedKey(Self.keyA, from: "David")
        let data = try #require(defaults.data(forKey: ImportKeyStore.recordDefaultsKey))
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(!text.contains(Self.keyA))
        #expect(text.contains(ImportKeyStore.fingerprint(of: Self.keyA)))
    }
}
