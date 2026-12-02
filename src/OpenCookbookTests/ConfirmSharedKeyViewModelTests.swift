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

    @Test("With no keys the sheet offers to add it")
    func newKey() throws {
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(), store: ImportKeyStore.inMemory())
        #expect(vm.state == .review)
        #expect(vm.selectionNote == nil)
        #expect(vm.confirmTitle == "Add Key")
        #expect(vm.headline == "David is sharing recipe import with you")
    }

    @Test("Without a name the headline says someone")
    func anonymousHeadline() throws {
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(from: nil), store: ImportKeyStore.inMemory())
        #expect(vm.headline == "Someone is sharing recipe import with you")
    }

    @Test("With another key selected, the sheet says imports will switch")
    func switchesSelection() throws {
        let store = ImportKeyStore.inMemory([(Self.ownKey, .own)])
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(), store: store)
        #expect(vm.state == .review)
        #expect(vm.confirmTitle == "Add Key")
        #expect(vm.selectionNote == "Imports will use this key instead of My Key (\(APIKeyFormat.masked(Self.ownKey))). You can switch back in Settings.")
    }

    @Test("A key already in the list is recognized")
    func alreadyAdded() throws {
        let store = ImportKeyStore.inMemory([(Self.sharedKey, .shared(from: "David"))])
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(), store: store)
        #expect(vm.state == .alreadyAdded)
        #expect(vm.selectionNote == nil)
    }

    // MARK: - Confirming

    @Test("A verified key is saved, Claude is selected, and the model is left alone")
    func confirmSuccess() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = ImportKeyStore.inMemory([(Self.ownKey, .own)])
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
        #expect(try store.readSelectedKey() == Self.sharedKey)
        #expect(store.selectedEntry()?.source == .shared(from: "David"))
        #expect(store.entry(matching: Self.ownKey) != nil)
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
        let secrets = InMemorySecretStorage()
        let store = ImportKeyStore.inMemory([(Self.ownKey, .own)], secrets: secrets)
        let writesBefore = secrets.writeCount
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
        #expect(try store.readSelectedKey() == Self.ownKey)
        #expect(secrets.writeCount == writesBefore)
        #expect(defaults.string(forKey: "importProvider") == "other")
        #expect(counter.keyChanges == 0)
    }

    @Test("Try again after a failure can succeed")
    func retryAfterFailure() async throws {
        let store = ImportKeyStore.inMemory()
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
        #expect(try store.readSelectedKey() == Self.sharedKey)
    }

    @Test("Closing the sheet during the check saves nothing")
    func cancelledDuringVerify() async throws {
        let secrets = InMemorySecretStorage()
        let store = ImportKeyStore.inMemory(secrets: secrets)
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

        #expect(secrets.writeCount == 0)
        #expect(store.entries().isEmpty)
        #expect(counter.keyChanges == 0)
        #expect(vm.state == .review)
    }

    @Test("A save error is reported")
    func saveFails() async throws {
        let secrets = InMemorySecretStorage()
        secrets.writeError = .saveFailed(-25299)
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(), store: ImportKeyStore.inMemory(secrets: secrets), verifier: { _ in }, defaults: try makeDefaults())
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
            store: ImportKeyStore.inMemory(),
            verifier: { _ in counter.verifyCalls += 1 },
            defaults: try makeDefaults()
        )
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        await vm.confirm()
        await vm.confirm()
        #expect(counter.verifyCalls == 1)
    }

    // MARK: - Already added

    @Test("A listed key that imports already use needs no choice")
    func alreadyInUse() throws {
        let store = ImportKeyStore.inMemory([(Self.sharedKey, .shared(from: "David"))])
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(), store: store)
        #expect(vm.state == .alreadyAdded)
        #expect(vm.isAlreadyInUse)
        #expect(vm.selectionNote == nil)
    }

    @Test("A listed key that isn't in use says which key is")
    func alreadyAddedNotInUse() throws {
        let store = ImportKeyStore.inMemory([(Self.sharedKey, .shared(from: "David")), (Self.ownKey, .own)])
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(), store: store)
        #expect(vm.state == .alreadyAdded)
        #expect(!vm.isAlreadyInUse)
        #expect(vm.selectionNote == "Imports use My Key (\(APIKeyFormat.masked(Self.ownKey))) right now.")
    }

    @Test("Use This Key selects the listed key and updates who shared it")
    func useExistingKey() throws {
        let store = ImportKeyStore.inMemory([(Self.sharedKey, .shared(from: "Old Name")), (Self.ownKey, .own)])
        let counter = Counter()
        let vm = ConfirmSharedKeyViewModel(
            payload: try Self.payload(from: "David"),
            store: store,
            onKeyChanged: { counter.keyChanges += 1 }
        )

        vm.useExistingKey()

        #expect(store.selectedEntry()?.source == .shared(from: "David"))
        #expect(try store.readSelectedKey() == Self.sharedKey)
        #expect(store.entries().count == 2)
        #expect(counter.keyChanges == 1)
    }

    @Test("Keep Current Key leaves imports on the current key")
    func keepCurrentKey() throws {
        let store = ImportKeyStore.inMemory([(Self.sharedKey, .shared(from: "Old Name")), (Self.ownKey, .own)])
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(from: "David"), store: store)

        vm.keepCurrentKey()

        #expect(try store.readSelectedKey() == Self.ownKey)
        #expect(store.entry(matching: Self.sharedKey)?.source == .shared(from: "David"))
    }

    @Test("Scanning a code for the person's own key never relabels it as shared")
    func ownKeyStaysOwn() throws {
        let store = ImportKeyStore.inMemory([(Self.sharedKey, .own)])
        let vm = ConfirmSharedKeyViewModel(payload: try Self.payload(from: "David"), store: store)

        vm.useExistingKey()

        #expect(store.selectedEntry()?.source == .own)
    }

}
