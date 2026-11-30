//
//  FakeImportKeyStore.swift
//  OpenCookbookTests
//
//  In-memory ImportKeyStoring for view model tests
//

import Foundation
@testable import OpenCookbook

@MainActor
final class FakeImportKeyStore: ImportKeyStoring {
    var key: String?
    /// Who shared the stored key; nil when it was entered by hand.
    var sharedFrom: String??
    /// When set, every write throws this error.
    var writeError: KeychainService.KeychainError?
    private(set) var writeCount = 0

    init(key: String? = nil, sharedFrom: String?? = nil) {
        self.key = key
        self.sharedFrom = sharedFrom
    }

    func readKey() throws(KeychainService.KeychainError) -> String? {
        key
    }

    func saveKey(_ key: String) throws(KeychainService.KeychainError) {
        if let writeError { throw writeError }
        writeCount += 1
        self.key = key
        sharedFrom = nil
    }

    func saveSharedKey(_ key: String, from: String?) throws(KeychainService.KeychainError) {
        if let writeError { throw writeError }
        writeCount += 1
        self.key = key
        sharedFrom = .some(from)
    }

    func deleteKey() throws(KeychainService.KeychainError) {
        if let writeError { throw writeError }
        writeCount += 1
        key = nil
        sharedFrom = nil
    }

    func sharedKeyStatus() -> SharedKeyStatus {
        guard key != nil, case .some(let from) = sharedFrom else { return .notShared }
        return .shared(from: from)
    }
}
