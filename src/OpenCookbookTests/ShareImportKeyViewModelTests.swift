//
//  ShareImportKeyViewModelTests.swift
//  OpenCookbookTests
//
//  Tests for ShareImportKeyViewModel
//

import Foundation
import Testing
@testable import OpenCookbook

@MainActor
@Suite("ShareImportKeyViewModel Tests")
struct ShareImportKeyViewModelTests {
    typealias APIError = AnthropicAPIService.APIError

    static let key = APIKeyFormatTests.fakeKey(suffix: "WKSP")
    static let ownKey = APIKeyFormatTests.fakeKey(suffix: "MINE")
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    func makeViewModel(
        store: ImportKeyStore? = nil,
        sharing: FakeKeySharing? = nil,
        log: KeyShareLog? = nil,
        verifier: @escaping KeyVerifier = { _ in }
    ) -> ShareImportKeyViewModel {
        ShareImportKeyViewModel(
            store: store ?? ImportKeyStore.inMemory(),
            verifier: verifier,
            sharing: sharing ?? FakeKeySharing(),
            log: log ?? KeyShareLog(defaults: InMemoryDefaults()),
            now: { Self.now }
        )
    }

    func fill(_ vm: ShareImportKeyViewModel, key: String = key, recipient: String = "sam@example.com") {
        vm.checklist = vm.checklist.map { _ in true }
        vm.recipientInput = recipient
        vm.keyInput = key
    }

    // MARK: - Form

    @Test("Nothing can be created until every checklist item is confirmed")
    func checklistRequired() {
        let vm = makeViewModel()
        vm.recipientInput = "sam@example.com"
        vm.keyInput = Self.key
        #expect(!vm.canCreate)
        vm.checklist = [true, true, false]
        #expect(!vm.canCreate)
        vm.checklist = [true, true, true]
        #expect(vm.canCreate)
    }

    @Test("Recipient must be an email address or phone number")
    func recipientValidation() {
        let vm = makeViewModel()
        fill(vm, recipient: "sam")
        #expect(vm.recipientError == "Enter an email address or phone number.")
        #expect(!vm.canCreate)
        vm.recipientInput = "+1 (555) 123-4567"
        #expect(vm.recipientError == nil)
        #expect(vm.canCreate)
    }

    @Test("A malformed key is flagged")
    func keyValidation() {
        let vm = makeViewModel()
        fill(vm, key: "not-a-key")
        #expect(vm.keyFormatError == ShareImportKeyViewModel.keyFormatMessage)
        #expect(!vm.canCreate)
    }

    @Test("Without iCloud, nothing can be created")
    func noAccount() async {
        let sharing = FakeKeySharing()
        sharing.isAccountAvailable = false
        let vm = makeViewModel(sharing: sharing)
        fill(vm)
        await vm.checkAccount()
        #expect(vm.isAccountAvailable == false)
        #expect(!vm.canCreate)
    }

    // MARK: - Creating

    @Test("A verified key becomes an invitation for that person, and is logged without the key")
    func createSuccess() async throws {
        let sharing = FakeKeySharing()
        let defaults = InMemoryDefaults()
        let log = KeyShareLog(defaults: defaults)
        let vm = makeViewModel(sharing: sharing, log: log)
        fill(vm)

        await vm.createInvitation()

        let share = try #require(vm.readyShare)
        #expect(sharing.created.count == 1)
        #expect(sharing.created.first?.key == Self.key)
        #expect(sharing.created.first?.recipient.emailAddress == "sam@example.com")
        let entry = try #require(log.entries().first)
        #expect(entry.recordName == share.recordName)
        #expect(entry.recipient == "sam@example.com")
        #expect(entry.status == .waiting)
        #expect(entry.maskedKey == APIKeyFormat.masked(Self.key))
        #expect(entry.expiresAt == Self.now.addingTimeInterval(CloudKitKeySharing.invitationLifetime))
        let stored = try #require(defaults.data(forKey: KeyShareLog.defaultsKey))
        #expect(!String(decoding: stored, as: UTF8.self).contains(Self.key))
    }

    @Test("A key Claude rejects isn't shared")
    func verifyFails() async {
        let sharing = FakeKeySharing()
        let vm = makeViewModel(sharing: sharing, verifier: { _ throws(APIError) in throw .invalidAPIKey })
        fill(vm)
        await vm.createInvitation()
        #expect(vm.state == .failed(SharedKeyMessages.ownerVerifyFailure(.invalidAPIKey)))
        #expect(sharing.created.isEmpty)
    }

    @Test("An unknown recipient is reported and nothing is logged")
    func recipientNotFound() async {
        let sharing = FakeKeySharing()
        sharing.createError = .recipientNotFound
        let log = KeyShareLog(defaults: InMemoryDefaults())
        let vm = makeViewModel(sharing: sharing, log: log)
        fill(vm)
        await vm.createInvitation()
        #expect(vm.state == .failed(KeyShareError.recipientNotFound.errorDescription ?? ""))
        #expect(log.entries().isEmpty)
    }

    @Test("Sharing a key from your own list asks first")
    func ownKeyAsks() async {
        let sharing = FakeKeySharing()
        let vm = makeViewModel(store: ImportKeyStore.inMemory([(Self.ownKey, .own)]), sharing: sharing)
        fill(vm, key: Self.ownKey)

        await vm.createInvitation()
        #expect(vm.showOwnKeyConfirmation)
        #expect(sharing.created.isEmpty)

        await vm.confirmShareOwnKey()
        #expect(vm.readyShare != nil)
    }

    @Test("Sending the same key to a second person warns")
    func duplicateWarning() async {
        let log = KeyShareLog(defaults: InMemoryDefaults())
        let vm = makeViewModel(log: log)
        fill(vm)
        await vm.createInvitation()
        vm.startOver()

        fill(vm, recipient: "SAM@example.com")
        #expect(vm.duplicateRecipient == nil)
        vm.recipientInput = "alex@example.com"
        #expect(vm.duplicateRecipient == "sam@example.com")
    }

    @Test("Editing during the check abandons it")
    func editDuringCheck() async {
        let sharing = FakeKeySharing()
        let (gate, release) = AsyncStream<Void>.makeStream()
        let vm = makeViewModel(sharing: sharing, verifier: { _ in for await _ in gate { break } })
        fill(vm)

        let task = Task { await vm.createInvitation() }
        while vm.state != .working { await Task.yield() }
        vm.recipientInput = "alex@example.com"
        release.yield()
        await task.value
        release.finish()

        #expect(sharing.created.isEmpty)
        #expect(vm.state == .working || vm.state == .editing)
    }

    @Test("Start Over clears the form, and Clear forgets the key")
    func clearing() async {
        let vm = makeViewModel()
        fill(vm)
        await vm.createInvitation()
        vm.startOver()
        #expect(vm.keyInput.isEmpty)
        #expect(vm.recipientInput.isEmpty)
        #expect(!vm.isChecklistComplete)
        #expect(vm.state == .editing)

        fill(vm)
        vm.clear()
        #expect(vm.keyInput.isEmpty)
    }
}
