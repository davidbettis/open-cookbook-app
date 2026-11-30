//
//  ConfirmSharedKeyViewModelTests.swift
//  OpenCookbookTests
//
//  Tests for ConfirmSharedKeyViewModel
//

import Foundation
import Testing
@testable import OpenCookbook

@MainActor
@Suite("ConfirmSharedKeyViewModel Tests")
struct ConfirmSharedKeyViewModelTests {
    typealias APIError = AnthropicAPIService.APIError

    static let sharedKey = APIKeyFormatTests.fakeKey(suffix: "SHRD")
    static let ownKey = APIKeyFormatTests.fakeKey(suffix: "MINE")

    let suiteName = "ConfirmSharedKeyViewModelTests-\(UUID().uuidString)"

    /// A fresh defaults suite with the person's own settings already chosen.
    func makeDefaults() throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.set("other", forKey: "importProvider")
        defaults.set("claude-opus-4-6", forKey: "claudeModel")
        return defaults
    }

    static func payload(from: String? = "David") throws -> SharedKeyPayload {
        try SharedKeyPayload(key: sharedKey, from: from)
    }

    /// Counts calls to a verifier and onKeyChanged.
    @MainActor final class Counter {
        var verifyCalls = 0
        var keyChanges = 0
    }

    // MARK: - Initial state

    @Test("With no stored key the sheet offers to add it")
    func newKey() throws {
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(), store: FakeImportKeyStore())
        #expect(vm.state == .review)
        #expect(!vm.replacesExistingKey)
        #expect(vm.confirmTitle == "Add Key")
        #expect(vm.headline == "David is sharing recipe import with you")
    }

    @Test("Without a name the headline says someone")
    func anonymousHeadline() throws {
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(from: nil), store: FakeImportKeyStore())
        #expect(vm.headline == "Someone is sharing recipe import with you")
    }

    @Test("A different stored key will be replaced")
    func replacesKey() throws {
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(), store: FakeImportKeyStore(key: Self.ownKey))
        #expect(vm.state == .review)
        #expect(vm.replacesExistingKey)
        #expect(vm.confirmTitle == "Replace Key")
    }

    @Test("An empty stored key doesn't count as one to replace")
    func emptyStoredKey() throws {
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(), store: FakeImportKeyStore(key: ""))
        #expect(!vm.replacesExistingKey)
    }

    @Test("The same key is already set up")
    func alreadyInstalled() throws {
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(), store: FakeImportKeyStore(key: Self.sharedKey))
        #expect(vm.state == .alreadyInstalled)
        #expect(!vm.replacesExistingKey)
    }

    // MARK: - Confirming

    @Test("A verified key is saved, Claude is selected, and the model is left alone")
    func confirmSuccess() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = FakeImportKeyStore(key: Self.ownKey)
        let counter = Counter()
        let vm = ConfirmSharedKeyViewModel(
            payload: try Self.payload(),
            store: store,
            verifier: { _ in counter.verifyCalls += 1 },
            defaults: defaults,
            onKeyChanged: { counter.keyChanges += 1 }
        )

        await vm.confirm()

        #expect(vm.state == .saved)
        #expect(store.key == Self.sharedKey)
        #expect(store.sharedKeyStatus() == .shared(from: "David"))
        #expect(defaults.string(forKey: "importProvider") == "claude")
        #expect(defaults.string(forKey: "claudeModel") == "claude-opus-4-6")
        #expect(counter.verifyCalls == 1)
        #expect(counter.keyChanges == 1)
    }

    @Test("A failed check saves nothing and explains why", arguments: [
        (APIError.invalidAPIKey, "This key isn't valid anymore. Ask David for a new code."),
        (APIError.usageLimitReached(message: ""), "This key has reached its spending limit. Ask David to raise it."),
        (APIError.networkError(underlying: "offline"), SharedKeyMessages.networkFailure)
    ])
    func confirmFailure(error: APIError, message: String) async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = FakeImportKeyStore(key: Self.ownKey)
        let counter = Counter()
        let vm = ConfirmSharedKeyViewModel(
            payload: try Self.payload(),
            store: store,
            verifier: { _ throws(APIError) in throw error },
            defaults: defaults,
            onKeyChanged: { counter.keyChanges += 1 }
        )

        await vm.confirm()

        #expect(vm.state == .failed(message))
        #expect(store.key == Self.ownKey)
        #expect(store.writeCount == 0)
        #expect(defaults.string(forKey: "importProvider") == "other")
        #expect(counter.keyChanges == 0)
    }

    @Test("Try again after a failure can succeed")
    func retryAfterFailure() async throws {
        let store = FakeImportKeyStore()
        let counter = Counter()
        let vm = ConfirmSharedKeyViewModel(
            payload: try Self.payload(),
            store: store,
            verifier: { _ throws(APIError) in
                counter.verifyCalls += 1
                if counter.verifyCalls == 1 { throw .networkError(underlying: "offline") }
            },
            defaults: try makeDefaults()
        )
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        await vm.confirm()
        #expect(vm.state == .failed(SharedKeyMessages.networkFailure))
        await vm.confirm()
        #expect(vm.state == .saved)
        #expect(store.key == Self.sharedKey)
    }

    @Test("Closing the sheet during the check saves nothing")
    func cancelledDuringVerify() async throws {
        let store = FakeImportKeyStore()
        let counter = Counter()
        // Keep the continuation alive: a released continuation ends the stream early.
        let (gate, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        let vm = ConfirmSharedKeyViewModel(
            payload: try Self.payload(),
            store: store,
            // Waits until the task is cancelled, then returns as if verification passed.
            verifier: { _ in for await _ in gate {} },
            defaults: try makeDefaults(),
            onKeyChanged: { counter.keyChanges += 1 }
        )
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let task = Task { await vm.confirm() }
        while vm.state != .verifying { await Task.yield() }
        task.cancel()
        await task.value

        #expect(store.writeCount == 0)
        #expect(store.key == nil)
        #expect(counter.keyChanges == 0)
        #expect(vm.state == .review)
    }

    @Test("A save error is reported")
    func saveFails() async throws {
        let store = FakeImportKeyStore()
        store.writeError = .saveFailed(-25299)
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(), store: store, verifier: { _ in }, defaults: try makeDefaults())
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        await vm.confirm()

        guard case .failed(let message) = vm.state else {
            Issue.record("Expected a failure, got \(vm.state)")
            return
        }
        #expect(message.hasPrefix("Couldn't save the key."))
    }

    @Test("Confirm does nothing while already verifying or saved")
    func confirmIgnoredWhenNotReviewing() async throws {
        let counter = Counter()
        let vm = ConfirmSharedKeyViewModel(
            payload: try Self.payload(),
            store: FakeImportKeyStore(),
            verifier: { _ in counter.verifyCalls += 1 },
            defaults: try makeDefaults()
        )
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        await vm.confirm()
        await vm.confirm()
        #expect(counter.verifyCalls == 1)
    }

    // MARK: - Already installed

    @Test("An installed key gets the new sharer's name")
    func alreadyInstalledUpdatesName() throws {
        let store = FakeImportKeyStore(key: Self.sharedKey, sharedFrom: .some("Old Name"))
        let counter = Counter()
        let vm = ConfirmSharedKeyViewModel(
            payload: try Self.payload(from: "David"),
            store: store,
            onKeyChanged: { counter.keyChanges += 1 }
        )

        vm.finishAlreadyInstalled()

        #expect(store.sharedKeyStatus() == .shared(from: "David"))
        #expect(counter.keyChanges == 1)
    }

    @Test("An installed key with the same sharer isn't rewritten")
    func alreadyInstalledSameName() throws {
        let store = FakeImportKeyStore(key: Self.sharedKey, sharedFrom: .some("David"))
        let counter = Counter()
        let vm = ConfirmSharedKeyViewModel(
            payload: try Self.payload(from: "David"),
            store: store,
            onKeyChanged: { counter.keyChanges += 1 }
        )

        vm.finishAlreadyInstalled()

        #expect(store.writeCount == 0)
        #expect(counter.keyChanges == 0)
    }
}
