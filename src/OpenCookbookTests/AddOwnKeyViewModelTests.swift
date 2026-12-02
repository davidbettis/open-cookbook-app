//
//  AddOwnKeyViewModelTests.swift
//  OpenCookbookTests
//
//  Tests for AddOwnKeyViewModel
//

import Foundation
import Testing
@testable import OpenCookbook

@MainActor
@Suite("AddOwnKeyViewModel Tests")
struct AddOwnKeyViewModelTests {
    typealias APIError = AnthropicAPIService.APIError

    static let key = APIKeyFormatTests.fakeKey(suffix: "MINE")
    static let sharedKey = APIKeyFormatTests.fakeKey(suffix: "SHRD")

    @MainActor final class Counter {
        var verifyCalls = 0
        var keyChanges = 0
    }

    func makeViewModel(
        store: ImportKeyStore,
        counter: Counter,
        verifier: @escaping KeyVerifier
    ) -> AddOwnKeyViewModel {
        AddOwnKeyViewModel(
            store: store,
            verifier: verifier,
            onKeyChanged: { counter.keyChanges += 1 }
        )
    }

    /// A view model whose verifier always succeeds and counts its calls.
    func makeViewModel(store: ImportKeyStore, counter: Counter) -> AddOwnKeyViewModel {
        makeViewModel(store: store, counter: counter, verifier: { _ in counter.verifyCalls += 1 })
    }

    func makeViewModel() -> AddOwnKeyViewModel {
        makeViewModel(store: .inMemory(), counter: Counter())
    }

    func makeViewModel(store: ImportKeyStore, verifier: @escaping KeyVerifier) -> AddOwnKeyViewModel {
        makeViewModel(store: store, counter: Counter(), verifier: verifier)
    }

    @Test("An empty field can't be added and shows no error")
    func emptyField() {
        let vm = makeViewModel()
        #expect(!vm.canAdd)
        #expect(vm.formatMessage == nil)
    }

    @Test("Something that isn't a key explains the format")
    func badFormat() {
        let vm = makeViewModel()
        vm.keyInput = "hello"
        #expect(!vm.canAdd)
        #expect(vm.formatMessage == AddOwnKeyViewModel.formatError)
    }

    @Test("A verified key is added as the person's own and selected")
    func addSuccess() async throws {
        let store = ImportKeyStore.inMemory([(Self.sharedKey, .shared(from: "David"))])
        let counter = Counter()
        let vm = makeViewModel(store: store, counter: counter)
        vm.keyInput = "  \(Self.key)\n"

        await vm.add()

        #expect(vm.state == .added)
        #expect(vm.keyInput.isEmpty)
        #expect(store.entries().count == 2)
        #expect(store.selectedEntry()?.source == .own)
        #expect(try store.readSelectedKey() == Self.key)
        #expect(counter.verifyCalls == 1)
        #expect(counter.keyChanges == 1)
    }

    @Test("A failed check adds nothing and explains why", arguments: [
        (APIError.invalidAPIKey, "Claude rejected this key. Make sure you copied the whole key from the Console."),
        (APIError.usageLimitReached(message: ""), "This key has reached its spending limit. Raise it in the Claude Console, or use another key."),
        (APIError.networkError(underlying: "offline"), SharedKeyMessages.networkFailure)
    ])
    func addFailure(error: APIError, message: String) async {
        let store = ImportKeyStore.inMemory()
        let counter = Counter()
        let vm = makeViewModel(store: store, counter: counter, verifier: { _ throws(APIError) in throw error })
        vm.keyInput = Self.key

        await vm.add()

        #expect(vm.state == .failed(message))
        #expect(store.entries().isEmpty)
        #expect(counter.keyChanges == 0)
    }

    @Test("Editing the key after a failure clears the error")
    func editClearsFailure() async {
        let vm = makeViewModel(store: .inMemory(), verifier: { _ throws(APIError) in throw .invalidAPIKey })
        vm.keyInput = Self.key
        await vm.add()

        vm.keyInput = Self.sharedKey

        #expect(vm.state == .editing)
        #expect(vm.canAdd)
    }

    @Test("A key already in the list is selected without a check, and stays shared")
    func addListedKey() async throws {
        let store = ImportKeyStore.inMemory([
            (Self.key, .shared(from: "David")),
            (Self.sharedKey, .shared(from: "Mom"))
        ])
        let counter = Counter()
        let vm = makeViewModel(store: store, counter: counter)
        vm.keyInput = Self.key

        await vm.add()

        #expect(vm.state == .added)
        #expect(counter.verifyCalls == 0)
        #expect(store.entries().count == 2)
        #expect(store.selectedEntry()?.source == .shared(from: "David"))
        #expect(try store.readSelectedKey() == Self.key)
    }

    @Test("Leaving the screen during the check lets the person try again")
    func cancelledDuringCheck() async {
        let store = ImportKeyStore.inMemory()
        let (gate, release) = AsyncStream<Void>.makeStream()
        defer { release.finish() }
        // Waits until the task is cancelled, then returns as if the check passed.
        let vm = makeViewModel(store: store, verifier: { _ in for await _ in gate {} })
        vm.keyInput = Self.key

        let task = Task { await vm.add() }
        while vm.state != .verifying { await Task.yield() }
        task.cancel()
        await task.value

        #expect(vm.state == .editing)
        #expect(vm.canAdd)
        #expect(store.entries().isEmpty)
    }

    @Test("Editing during the check abandons it")
    func editDuringCheck() async {
        let store = ImportKeyStore.inMemory()
        let (gate, release) = AsyncStream<Void>.makeStream()
        let vm = makeViewModel(store: store, verifier: { _ in for await _ in gate { break } })
        vm.keyInput = Self.key

        let task = Task { await vm.add() }
        while vm.state != .verifying { await Task.yield() }
        vm.keyInput = Self.sharedKey
        release.yield()
        await task.value
        release.finish()

        #expect(vm.state == .editing)
        #expect(store.entries().isEmpty)
    }
}
