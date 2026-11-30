//
//  PreviewImportKeyStore.swift
//  OpenCookbook
//
//  In-memory key store and fake verifiers for SwiftUI previews
//

#if DEBUG
import Foundation

/// Keeps keys in memory so previews never touch the real Keychain.
@MainActor
final class PreviewImportKeyStore: ImportKeyStoring {
    private var key: String?
    private var sharedFrom: String??

    init(key: String? = nil, sharedFrom: String?? = nil) {
        self.key = key
        self.sharedFrom = sharedFrom
    }

    func readKey() throws(KeychainService.KeychainError) -> String? { key }

    func saveKey(_ key: String) throws(KeychainService.KeychainError) {
        self.key = key
        sharedFrom = nil
    }

    func saveSharedKey(_ key: String, from: String?) throws(KeychainService.KeychainError) {
        self.key = key
        sharedFrom = .some(from)
    }

    func deleteKey() throws(KeychainService.KeychainError) {
        key = nil
        sharedFrom = nil
    }

    func sharedKeyStatus() -> SharedKeyStatus {
        guard key != nil, case .some(let from) = sharedFrom else { return .notShared }
        return .shared(from: from)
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
