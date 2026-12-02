//
//  PreviewImportKeyStore.swift
//  OpenCookbook
//
//  In-memory key storage and fake verifiers for SwiftUI previews and tests
//

#if DEBUG
import Foundation

/// Keeps secrets in memory, for previews and tests.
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

/// Keeps defaults in memory, for previews and tests.
final class InMemoryDefaults: DataDefaults, @unchecked Sendable {
    var values: [String: Any] = [:]

    func data(forKey defaultName: String) -> Data? { values[defaultName] as? Data }
    func set(_ value: Any?, forKey defaultName: String) { values[defaultName] = value }
    func removeObject(forKey defaultName: String) { values[defaultName] = nil }
}

extension ImportKeyStore {
    /// A store kept entirely in memory. The keys are added in order and the last one is selected.
    static func inMemory(
        _ keys: [(key: String, source: ImportKeyEntry.Source)] = [],
        secrets: InMemorySecretStorage = InMemorySecretStorage(),
        defaults: InMemoryDefaults = InMemoryDefaults()
    ) -> ImportKeyStore {
        let store = ImportKeyStore(secrets: secrets, defaults: defaults)
        for (key, source) in keys {
            // In-memory writes only fail when a test sets writeError, which it does afterwards.
            _ = try? store.add(key, source: source)
        }
        return store
    }
}

enum PreviewKeys {
    // Built from the prefix so the repo never contains a literal key-shaped string.
    static let shared = APIKeyFormat.prefix + "preview-0000000000000000000000000000pQAA"
    static let own = APIKeyFormat.prefix + "preview-0000000000000000000000000000MINE"

    static func payload(from: String? = "David") -> SharedKeyPayload {
        // Force try is safe: the preview key is a fixed, valid constant.
        try! SharedKeyPayload(key: shared, from: from)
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
