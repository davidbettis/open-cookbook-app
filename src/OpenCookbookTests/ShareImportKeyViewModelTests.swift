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

    static let workspaceKey = APIKeyFormatTests.fakeKey(suffix: "WKSP")
    static let ownKey = APIKeyFormatTests.fakeKey(suffix: "MINE")

    @MainActor final class Spy {
        var verifyCalls = 0
        var copied: [URL] = []
    }

    let suiteName = "ShareImportKeyViewModelTests-\(UUID().uuidString)"

    func makeDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: suiteName))
    }

    func cleanUp() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func makeViewModel(
        store: ImportKeyStore,
        spy: Spy,
        verifier: @escaping KeyVerifier
    ) throws -> ShareImportKeyViewModel {
        ShareImportKeyViewModel(
            store: store,
            verifier: verifier,
            defaults: try makeDefaults(),
            writePasteboard: { spy.copied.append($0) }
        )
    }

    /// A view model whose app key is `ownKey` and whose verifier always succeeds.
    func makeViewModel(store: ImportKeyStore? = nil, spy: Spy? = nil) throws -> ShareImportKeyViewModel {
        let spy = spy ?? Spy()
        return try makeViewModel(
            store: store ?? ImportKeyStore.inMemory([(Self.ownKey, .own)]),
            spy: spy,
            verifier: { _ in spy.verifyCalls += 1 }
        )
    }

    // MARK: - Input

    @Test("An empty field shows no error and can't create")
    func emptyInput() throws {
        defer { cleanUp() }
        let vm = try makeViewModel()
        #expect(vm.keyFormatError == nil)
        #expect(!vm.canCreate)
    }

    @Test("A malformed key shows an error and can't create")
    func malformedKey() throws {
        defer { cleanUp() }
        let vm = try makeViewModel()
        vm.keyInput = "my-secret"
        #expect(vm.keyFormatError == ShareImportKeyViewModel.ownFormatError)
        #expect(!vm.canCreate)
    }

    @Test("A well-formed key with whitespace around it can create")
    func wellFormedKey() throws {
        defer { cleanUp() }
        let vm = try makeViewModel()
        vm.keyInput = "  \(Self.workspaceKey)\n"
        #expect(vm.keyFormatError == nil)
        #expect(vm.canCreate)
    }

    @Test("The owner's name is remembered and limited to 40 characters")
    func ownerName() throws {
        defer { cleanUp() }
        let vm = try makeViewModel()
        vm.fromName = String(repeating: "n", count: 45)
        #expect(vm.fromName.count == 40)

        let again = try makeViewModel()
        #expect(again.fromName.count == 40)
    }

    // MARK: - Creating a code

    @Test("A verified key produces a code that reads back")
    func createsCode() async throws {
        defer { cleanUp() }
        let spy = Spy()
        let vm = try makeViewModel(spy: spy)
        vm.keyInput = Self.workspaceKey
        vm.fromName = "David"

        await vm.createCode()

        let payload = try #require(vm.readyPayload)
        #expect(payload.key == Self.workspaceKey)
        #expect(payload.from == "David")
        #expect(spy.verifyCalls == 1)

        let png = try #require(vm.qrImage?.pngData())
        let decoded = try await QRCodeService.decodePayloads(in: png)
        #expect(decoded == [payload.url.absoluteString])
    }

    @Test("An empty name leaves from out of the code")
    func noName() async throws {
        defer { cleanUp() }
        let vm = try makeViewModel()
        vm.keyInput = Self.workspaceKey
        await vm.createCode()
        #expect(vm.readyPayload?.from == nil)
    }

    @Test("Sharing the app's own key asks first and doesn't verify")
    func ownKeyAsks() async throws {
        defer { cleanUp() }
        let spy = Spy()
        let vm = try makeViewModel(spy: spy)
        vm.keyInput = Self.ownKey

        await vm.createCode()

        #expect(vm.showOwnKeyConfirmation)
        #expect(spy.verifyCalls == 0)
        #expect(vm.state == .editing)
    }

    @Test("Sharing a key that's in the list but not selected still asks first")
    func sharingUnselectedListedKeyAsks() async throws {
        defer { cleanUp() }
        let spy = Spy()
        let store = ImportKeyStore.inMemory([(Self.workspaceKey, .own), (Self.ownKey, .own)])
        let vm = try makeViewModel(store: store, spy: spy)
        vm.keyInput = Self.workspaceKey

        await vm.createCode()

        #expect(vm.showOwnKeyConfirmation)
        #expect(spy.verifyCalls == 0)
    }

    @Test("Confirming the own-key warning continues")
    func ownKeyConfirmed() async throws {
        defer { cleanUp() }
        let spy = Spy()
        let vm = try makeViewModel(spy: spy)
        vm.keyInput = Self.ownKey

        await vm.createCode()
        await vm.confirmShareOwnKey()

        #expect(!vm.showOwnKeyConfirmation)
        #expect(spy.verifyCalls == 1)
        #expect(vm.readyPayload?.key == Self.ownKey)
    }

    @Test("Verification failures explain what to fix", arguments: [
        (APIError.invalidAPIKey, "Claude rejected this key. Make sure you copied the whole key from the Console."),
        (APIError.usageLimitReached(message: ""), "This key's workspace has already hit its spend limit. Raise it before sharing."),
        (APIError.networkError(underlying: "offline"), SharedKeyMessages.networkFailure)
    ])
    func verifyFailure(error: APIError, message: String) async throws {
        defer { cleanUp() }
        let vm = try makeViewModel(
            store: ImportKeyStore.inMemory([(Self.ownKey, .own)]),
            spy: Spy(),
            verifier: { _ throws(APIError) in throw error }
        )
        vm.keyInput = Self.workspaceKey

        await vm.createCode()

        #expect(vm.state == .failed(message))
        #expect(vm.qrImage == nil)
    }

    @Test("Editing the key discards the code")
    func editingDiscards() async throws {
        defer { cleanUp() }
        let vm = try makeViewModel()
        vm.keyInput = Self.workspaceKey
        await vm.createCode()
        #expect(vm.readyPayload != nil)

        vm.keyInput += "x"

        #expect(vm.state == .editing)
        #expect(vm.qrImage == nil)
    }

    @Test("Changing the name discards the code")
    func renamingDiscards() async throws {
        defer { cleanUp() }
        let vm = try makeViewModel()
        vm.keyInput = Self.workspaceKey
        await vm.createCode()
        vm.fromName = "Someone Else"
        #expect(vm.readyPayload == nil)
    }

    @Test("Editing during the check abandons it")
    func editingDuringVerify() async throws {
        defer { cleanUp() }
        let (gate, continuation) = AsyncStream<Void>.makeStream()
        let vm = try makeViewModel(
            store: ImportKeyStore.inMemory([(Self.ownKey, .own)]),
            spy: Spy(),
            verifier: { _ in for await _ in gate { break } }
        )
        vm.keyInput = Self.workspaceKey

        let task = Task { await vm.createCode() }
        while vm.state != .verifying { await Task.yield() }
        vm.keyInput = APIKeyFormatTests.fakeKey(suffix: "NEW1")
        continuation.yield()
        await task.value
        continuation.finish()

        #expect(vm.state == .editing)
        #expect(vm.qrImage == nil)
    }

    @Test("A failed check for an earlier key doesn't block the current one")
    func staleFailureIgnored() async throws {
        defer { cleanUp() }
        let firstKey = Self.workspaceKey
        let secondKey = APIKeyFormatTests.fakeKey(suffix: "NEW2")
        let (firstGate, releaseFirst) = AsyncStream<Void>.makeStream()
        let (secondGate, releaseSecond) = AsyncStream<Void>.makeStream()
        let vm = try makeViewModel(
            store: ImportKeyStore.inMemory([(Self.ownKey, .own)]),
            spy: Spy(),
            verifier: { key throws(APIError) in
                if key == firstKey {
                    for await _ in firstGate { break }
                    throw .invalidAPIKey
                }
                for await _ in secondGate { break }
            }
        )

        vm.keyInput = firstKey
        let first = Task { await vm.createCode() }
        while vm.state != .verifying { await Task.yield() }

        vm.keyInput = secondKey
        let second = Task { await vm.createCode() }
        while vm.state != .verifying { await Task.yield() }

        releaseFirst.yield()
        await first.value
        #expect(vm.state == .verifying)

        releaseSecond.yield()
        await second.value
        releaseFirst.finish()
        releaseSecond.finish()

        #expect(vm.readyPayload?.key == secondKey)
        #expect(vm.qrImage != nil)
    }

    // MARK: - Copy and clear

    @Test("Copy Link copies the share link")
    func copyLink() async throws {
        defer { cleanUp() }
        let spy = Spy()
        let vm = try makeViewModel(spy: spy)
        vm.keyInput = Self.workspaceKey
        await vm.createCode()

        vm.copyLink()

        #expect(spy.copied == [try #require(vm.readyPayload).url])
        #expect(vm.didCopyLink)
    }

    @Test("Copy Link does nothing before a code exists")
    func copyLinkWithoutCode() throws {
        defer { cleanUp() }
        let spy = Spy()
        let vm = try makeViewModel(spy: spy)
        vm.copyLink()
        #expect(spy.copied.isEmpty)
    }

    @Test("Closing the code keeps the key and name for another code")
    func dismissCodeKeepsInput() async throws {
        defer { cleanUp() }
        let spy = Spy()
        let vm = try makeViewModel(spy: spy)
        vm.keyInput = Self.workspaceKey
        vm.fromName = "David"
        await vm.createCode()
        #expect(vm.readyPayload != nil)

        vm.dismissCode()

        #expect(vm.readyPayload == nil)
        #expect(vm.qrImage == nil)
        #expect(vm.state == .editing)
        #expect(vm.keyInput == Self.workspaceKey)
        #expect(vm.fromName == "David")

        await vm.createCode()
        #expect(vm.readyPayload?.from == "David")
        #expect(spy.verifyCalls == 2)
    }

    @Test("Closing the code does nothing while a check is running")
    func dismissCodeDuringVerify() async throws {
        defer { cleanUp() }
        let (gate, release) = AsyncStream<Void>.makeStream()
        let vm = try makeViewModel(
            store: ImportKeyStore.inMemory([(Self.ownKey, .own)]),
            spy: Spy(),
            verifier: { _ in for await _ in gate { break } }
        )
        vm.keyInput = Self.workspaceKey

        let task = Task { await vm.createCode() }
        while vm.state != .verifying { await Task.yield() }
        vm.dismissCode()
        #expect(vm.state == .verifying)

        release.yield()
        await task.value
        release.finish()
        #expect(vm.readyPayload != nil)
    }

    @Test("Clear forgets the key and the code but keeps the name")
    func clearForgets() async throws {
        defer { cleanUp() }
        let vm = try makeViewModel()
        vm.keyInput = Self.workspaceKey
        vm.fromName = "David"
        await vm.createCode()

        vm.clear()

        #expect(vm.keyInput.isEmpty)
        #expect(vm.state == .editing)
        #expect(vm.qrImage == nil)
        #expect(vm.fromName == "David")
    }

    @Test("The shared key is never saved to the store")
    func neverStoresSharedKey() async throws {
        defer { cleanUp() }
        let secrets = InMemorySecretStorage()
        let store = ImportKeyStore.inMemory([(Self.ownKey, .own)], secrets: secrets)
        let writesBefore = secrets.writeCount
        let vm = try makeViewModel(store: store)
        vm.keyInput = Self.workspaceKey
        await vm.createCode()
        vm.clear()

        #expect(secrets.writeCount == writesBefore)
        #expect(store.entries().count == 1)
        #expect(try store.readSelectedKey() == Self.ownKey)
    }
}
