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

    @MainActor final class Counter {
        var verifyCalls = 0
        var keyChanges = 0
    }

    static func contents(key: String = sharedKey, expiresAt: Date? = .distantFuture) -> SharedKeyRecordContents {
        SharedKeyRecordContents(key: key, version: 1, provider: "claude", expiresAt: expiresAt)
    }

    func makeDefaults() throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.set("other", forKey: "importProvider")
        defaults.set("claude-opus-4-6", forKey: "claudeModel")
        return defaults
    }

    func makeViewModel(
        store: ImportKeyStore? = nil,
        sharing: FakeKeySharing? = nil,
        owner: String? = "David Bettis",
        defaults: UserDefaults = .standard,
        counter: Counter? = nil,
        verifier: @escaping KeyVerifier = { _ in }
    ) -> ConfirmSharedKeyViewModel {
        let counter = counter ?? Counter()
        return ConfirmSharedKeyViewModel(
            share: IncomingShare(ownerName: owner),
            store: store ?? ImportKeyStore.inMemory(),
            verifier: { key throws(AnthropicAPIService.APIError) in
                counter.verifyCalls += 1
                try await verifier(key)
            },
            sharing: sharing ?? FakeKeySharing(contents: Self.contents()),
            defaults: defaults,
            onKeyChanged: { counter.keyChanges += 1 }
        )
    }

    // MARK: - Loading

    @Test("The sheet names the sender from iCloud and shows the key before accepting")
    func loadsPreview() async {
        let sharing = FakeKeySharing(contents: Self.contents())
        let vm = makeViewModel(sharing: sharing)
        #expect(vm.state == .loading)
        await vm.load()

        #expect(vm.state == .review)
        #expect(vm.headline == "David Bettis is sharing recipe import with you")
        #expect(vm.billingNote == "Imports will be billed to David Bettis. They can turn it off at any time.")
        #expect(vm.maskedKey == APIKeyFormat.masked(Self.sharedKey))
        #expect(sharing.receiveCount == 0)
    }

    @Test("Without a name the sheet says someone")
    func anonymous() {
        let vm = makeViewModel(owner: nil)
        #expect(vm.headline == "Someone is sharing recipe import with you")
        #expect(vm.billingNote.contains("the person who shared it"))
    }

    @Test("If the invitation can't be read yet, the sheet still offers to add it")
    func noPreview() async {
        let sharing = FakeKeySharing(contents: Self.contents())
        sharing.canPreview = false
        let vm = makeViewModel(sharing: sharing)
        await vm.load()
        #expect(vm.state == .review)
        #expect(vm.maskedKey == nil)
    }

    @Test("The sender opening their own invitation is told so, without touching iCloud")
    func ownInvitation() async {
        let sharing = FakeKeySharing(contents: Self.contents())
        let vm = ConfirmSharedKeyViewModel(
            share: IncomingShare(ownerName: "David Bettis", isOwnInvitation: true),
            store: ImportKeyStore.inMemory(),
            sharing: sharing
        )
        await vm.load()
        #expect(vm.state == .unavailable(ConfirmSharedKeyViewModel.ownInvitationMessage))
        await vm.confirm()
        #expect(sharing.receiveCount == 0)
    }

    @Test("An expired invitation can't be used")
    func expired() async {
        let vm = makeViewModel(sharing: FakeKeySharing(contents: Self.contents(expiresAt: .distantPast)))
        await vm.load()
        #expect(vm.state == .unavailable("This invitation has expired. Ask David Bettis to send a new one."))
    }

    @Test("With another key selected, the sheet says imports will switch")
    func switchesSelection() async {
        let vm = makeViewModel(store: ImportKeyStore.inMemory([(Self.ownKey, .own)]))
        await vm.load()
        #expect(vm.selectionNote == "Imports will use this key instead of My Key (\(APIKeyFormat.masked(Self.ownKey))). You can switch back in Settings.")
    }

    @Test("A key already in the list is recognized before accepting")
    func alreadyAdded() async {
        let sharing = FakeKeySharing(contents: Self.contents())
        let vm = makeViewModel(store: ImportKeyStore.inMemory([(Self.sharedKey, .shared(from: "Old Name"))]), sharing: sharing)
        await vm.load()
        #expect(vm.state == .alreadyAdded)
        #expect(vm.isAlreadyInUse)
        #expect(sharing.receiveCount == 0)
    }

    // MARK: - Adding

    @Test("Add Key accepts, verifies, and saves the key as shared by the sender")
    func confirmSuccess() async throws {
        let defaults = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = ImportKeyStore.inMemory([(Self.ownKey, .own)])
        let sharing = FakeKeySharing(contents: Self.contents())
        let counter = Counter()
        let vm = makeViewModel(store: store, sharing: sharing, defaults: defaults, counter: counter)
        await vm.load()

        await vm.confirm()

        #expect(vm.state == .saved)
        #expect(sharing.receiveCount == 1)
        #expect(counter.verifyCalls == 1)
        #expect(counter.keyChanges == 1)
        #expect(store.selectedEntry()?.source == .shared(from: "David Bettis"))
        #expect(defaults.string(forKey: "importProvider") == "claude")
        #expect(defaults.string(forKey: "claudeModel") == "claude-opus-4-6")
    }

    @Test("A key that fails Anthropic's check isn't saved")
    func verifyFails() async {
        let store = ImportKeyStore.inMemory()
        let vm = makeViewModel(store: store, verifier: { _ throws(APIError) in throw .invalidAPIKey })
        await vm.load()
        await vm.confirm()

        #expect(vm.state == .failed("This key isn't valid anymore. Ask David Bettis to send a new one."))
        #expect(store.entries().isEmpty)
    }

    @Test("An invitation for another account, or canceled, can't be used", arguments: [
        (KeyShareError.unavailable, "This invitation isn't available. It may have been canceled, or sent to a different Apple Account. Ask David Bettis to send it again."),
        (KeyShareError.noAccount, "Sign in to iCloud in Settings to receive this key.")
    ])
    func receiveUnavailable(error: KeyShareError, message: String) async {
        let sharing = FakeKeySharing()
        sharing.receiveError = error
        let store = ImportKeyStore.inMemory()
        let vm = makeViewModel(store: store, sharing: sharing)
        await vm.load()
        await vm.confirm()
        #expect(vm.state == .unavailable(message))
        #expect(store.entries().isEmpty)
    }

    @Test("A network failure can be retried")
    func receiveNetwork() async {
        let sharing = FakeKeySharing()
        sharing.receiveError = .network
        let vm = makeViewModel(sharing: sharing)
        await vm.load()
        await vm.confirm()
        #expect(vm.state == .failed(KeyShareError.network.errorDescription ?? ""))

        sharing.contents = Self.contents()
        await vm.confirm()
        #expect(vm.state == .saved)
    }

    @Test("A key found to be listed only after accepting goes to the choice, not a second copy")
    func listedAfterAccepting() async {
        let store = ImportKeyStore.inMemory([(Self.sharedKey, .shared(from: "David Bettis")), (Self.ownKey, .own)])
        let sharing = FakeKeySharing(contents: Self.contents())
        sharing.canPreview = false
        let vm = makeViewModel(store: store, sharing: sharing)
        await vm.load()
        await vm.confirm()
        #expect(vm.state == .alreadyAdded)
        #expect(store.entries().count == 2)
    }

    @Test("Closing the sheet during the check writes nothing")
    func cancelledDuringCheck() async {
        let store = ImportKeyStore.inMemory()
        let (gate, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        let vm = makeViewModel(store: store, verifier: { _ in for await _ in gate {} })
        await vm.load()

        let task = Task { await vm.confirm() }
        while vm.state != .verifying { await Task.yield() }
        task.cancel()
        await task.value

        #expect(vm.state == .review)
        #expect(store.entries().isEmpty)
    }

    // MARK: - Already listed

    @Test("Use This Key accepts the invitation and selects the listed key")
    func useExistingKey() async {
        let store = ImportKeyStore.inMemory([(Self.sharedKey, .shared(from: "Old Name")), (Self.ownKey, .own)])
        let sharing = FakeKeySharing(contents: Self.contents())
        let counter = Counter()
        let vm = makeViewModel(store: store, sharing: sharing, counter: counter)
        await vm.load()
        #expect(vm.state == .alreadyAdded)
        #expect(!vm.isAlreadyInUse)

        await vm.useExistingKey()

        #expect(sharing.receiveCount == 1)
        #expect(store.selectedEntry()?.source == .shared(from: "David Bettis"))
        #expect(counter.keyChanges == 1)
    }

    @Test("Keep Current Key accepts the invitation but leaves the selection alone")
    func keepCurrentKey() async {
        let store = ImportKeyStore.inMemory([(Self.sharedKey, .shared(from: "Old Name")), (Self.ownKey, .own)])
        let sharing = FakeKeySharing(contents: Self.contents())
        let vm = makeViewModel(store: store, sharing: sharing)
        await vm.load()

        await vm.keepCurrentKey()

        #expect(sharing.receiveCount == 1)
        #expect(store.selectedEntry()?.source == .own)
        #expect(store.entry(matching: Self.sharedKey)?.source == .shared(from: "David Bettis"))
    }

    @Test("Scanning your own key never relabels it as shared")
    func ownKeyStaysOwn() async {
        let store = ImportKeyStore.inMemory([(Self.sharedKey, .own)])
        let vm = makeViewModel(store: store)
        await vm.load()
        await vm.useExistingKey()
        #expect(store.entry(matching: Self.sharedKey)?.source == .own)
    }
}
