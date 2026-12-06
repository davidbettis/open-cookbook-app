//
//  PreviewImportKeyStore.swift
//  OpenCookbook
//
//  In-memory key storage and fake verifiers for SwiftUI previews and tests
//

#if DEBUG
import CloudKit
import Foundation
import Security

/// Keeps device-only secrets from earlier builds in memory, for previews and tests.
@MainActor
final class InMemorySecretStorage: SecretStorage {
    var items: [String: String] = [:]
    /// When set, every write throws this error.
    var writeError: KeychainService.KeychainError?
    /// When set, every read throws this error.
    var readError: KeychainService.KeychainError?
    private(set) var writeCount = 0

    func read(account: String) throws(KeychainService.KeychainError) -> String? {
        if let readError { throw readError }
        return items[account]
    }

    func save(account: String, value: String) throws(KeychainService.KeychainError) {
        if let writeError { throw writeError }
        writeCount += 1
        items[account] = value
    }

    func delete(account: String) throws(KeychainService.KeychainError) {
        if let writeError { throw writeError }
        writeCount += 1
        items[account] = nil
    }
}

/// Keeps the key vault in memory, for previews and tests.
@MainActor
final class InMemoryKeyVault: KeyVault {
    var secrets: [UUID: String] = [:]
    var details: [UUID: Data] = [:]
    var selected: UUID?
    /// When set, reading a secret throws this error.
    var readError: KeychainService.KeychainError?
    /// When set, listing the keys throws this error.
    var listError: KeychainService.KeychainError?
    /// When set, every write throws this error.
    var writeError: KeychainService.KeychainError?
    /// When set, deleting a key throws this error.
    var deleteError: KeychainService.KeychainError?
    private(set) var writeCount = 0

    func items() throws(KeychainService.KeychainError) -> [VaultItem] {
        if let listError { throw listError }
        return details.map { VaultItem(id: $0.key, details: $0.value) }
    }

    func secret(for id: UUID) throws(KeychainService.KeychainError) -> String? {
        if let readError { throw readError }
        return secrets[id]
    }

    func add(id: UUID, secret: String, details: Data) throws(KeychainService.KeychainError) {
        try recordWrite()
        secrets[id] = secret
        self.details[id] = details
    }

    func updateDetails(id: UUID, details: Data) throws(KeychainService.KeychainError) {
        try recordWrite()
        guard self.details[id] != nil else { throw .saveFailed(errSecItemNotFound) }
        self.details[id] = details
    }

    func delete(id: UUID) throws(KeychainService.KeychainError) {
        if let deleteError { throw deleteError }
        try recordWrite()
        secrets[id] = nil
        details[id] = nil
    }

    func selectedID() throws(KeychainService.KeychainError) -> UUID? {
        if let listError { throw listError }
        return selected
    }

    func setSelectedID(_ id: UUID?) throws(KeychainService.KeychainError) {
        try recordWrite()
        selected = id
    }

    private func recordWrite() throws(KeychainService.KeychainError) {
        if let writeError { throw writeError }
        writeCount += 1
    }
}

/// Keeps defaults in memory, for previews and tests.
final class InMemoryDefaults: DataDefaults, @unchecked Sendable {
    var values: [String: Any] = [:]

    func data(forKey defaultName: String) -> Data? { values[defaultName] as? Data }
    func bool(forKey defaultName: String) -> Bool { values[defaultName] as? Bool ?? false }
    func set(_ value: Any?, forKey defaultName: String) { values[defaultName] = value }
    func removeObject(forKey defaultName: String) { values[defaultName] = nil }
}

extension ImportKeyStore {
    /// A store kept entirely in memory. The keys are added in order and the last one is selected.
    static func inMemory(
        _ keys: [(key: String, source: ImportKeyEntry.Source)] = [],
        vault: InMemoryKeyVault = InMemoryKeyVault(),
        localSecrets: InMemorySecretStorage = InMemorySecretStorage(),
        defaults: InMemoryDefaults = InMemoryDefaults()
    ) -> ImportKeyStore {
        let store = ImportKeyStore(vault: vault, localSecrets: localSecrets, defaults: defaults)
        for (key, source) in keys {
            // In-memory writes only fail when a test sets writeError, which it does afterwards.
            _ = try? store.add(key, source: source)
        }
        return store
    }
}

/// Stands in for iCloud in previews and tests.
@MainActor
final class FakeKeySharing: KeySharing {
    var isAccountAvailable = true
    /// What the invitation holds. Nil makes receiving fail with `receiveError`.
    var contents: SharedKeyRecordContents?
    /// False makes `preview` return nil, as when CloudKit won't read before accepting.
    var canPreview = true
    var receiveError: KeyShareError = .unavailable
    var createError: KeyShareError?
    var deleteError: KeyShareError?
    var listError: KeyShareError?
    var outgoing: [OutgoingShare] = []
    /// What opening a link returns. Nil makes it fail with `openError`.
    var linkedShare: IncomingShare? = IncomingShare(ownerName: "David Bettis")
    var openError: KeyShareError = .unavailable
    private(set) var openedURLs: [URL] = []

    private(set) var receiveCount = 0
    private(set) var listCount = 0
    private(set) var created: [(key: String, recipient: CKUserIdentity.LookupInfo)] = []
    private(set) var deleted: [String] = []

    init(contents: SharedKeyRecordContents? = nil) {
        self.contents = contents
    }

    func accountAvailable() async -> Bool {
        isAccountAvailable
    }

    func createShare(key: String, inviting recipient: CKUserIdentity.LookupInfo) async throws(KeyShareError) -> CreatedShare {
        if let createError { throw createError }
        created.append((key, recipient))
        let number = created.count
        // Force unwrap is safe: a fixed, valid URL literal.
        return CreatedShare(
            url: URL(string: "https://www.icloud.com/share/test\(number)")!,
            recordName: "record-\(number)",
            shareRecordName: "share-\(number)"
        )
    }

    func outgoingShares() async throws(KeyShareError) -> [OutgoingShare] {
        listCount += 1
        if let listError { throw listError }
        return outgoing
    }

    func deleteShare(recordName: String, shareRecordName: String) async throws(KeyShareError) {
        if let deleteError { throw deleteError }
        deleted.append(recordName)
        outgoing.removeAll { $0.recordName == recordName }
    }

    func incomingShare(from url: URL) async throws(KeyShareError) -> IncomingShare {
        openedURLs.append(url)
        guard let linkedShare else { throw openError }
        return linkedShare
    }

    func preview(_ share: IncomingShare) async -> SharedKeyRecordContents? {
        canPreview ? contents : nil
    }

    func receive(_ share: IncomingShare) async throws(KeyShareError) -> SharedKeyRecordContents {
        receiveCount += 1
        guard let contents else { throw receiveError }
        return contents
    }
}

enum PreviewKeys {
    // Built from the prefix so the repo never contains a literal key-shaped string.
    static let shared = APIKeyFormat.prefix + "preview-0000000000000000000000000000pQAA"
    static let own = APIKeyFormat.prefix + "preview-0000000000000000000000000000MINE"

    static func contents(key: String = shared, expiresAt: Date? = .distantFuture) -> SharedKeyRecordContents {
        SharedKeyRecordContents(key: key, version: 1, provider: "claude", expiresAt: expiresAt)
    }

    /// Succeeds after a short pause, so the progress state is visible.
    static let slowSuccess: KeyVerifier = { _ in
        try? await Task.sleep(for: .seconds(1.5))
    }

    /// Fails as if the key had been revoked.
    static let revoked: KeyVerifier = { _ throws(AnthropicAPIService.APIError) in
        try? await Task.sleep(for: .seconds(1))
        throw .invalidAPIKey
    }
}
#endif
