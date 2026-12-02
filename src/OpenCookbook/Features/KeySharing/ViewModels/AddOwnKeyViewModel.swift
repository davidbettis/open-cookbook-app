//
//  AddOwnKeyViewModel.swift
//  OpenCookbook
//
//  Verifies and adds a key the person entered themselves
//

import Foundation
import Observation

@MainActor
@Observable
final class AddOwnKeyViewModel {
    enum State: Equatable {
        case editing
        case verifying
        case added
        case failed(String)
    }

    var keyInput = "" {
        didSet {
            // Editing abandons a check in progress and clears an old error.
            if keyInput != oldValue, state != .added { state = .editing }
        }
    }
    private(set) var state: State = .editing

    /// Called after a key is added. Settable so a view can connect it to the
    /// environment's SharedKeyCoordinator once it appears.
    @ObservationIgnored var onKeyChanged: @MainActor () -> Void

    @ObservationIgnored private let store: any ImportKeyStoring
    @ObservationIgnored private let verifier: KeyVerifier

    static let formatError = "This doesn't look like a Claude API key. Keys start with \"sk-ant-\"."

    init(
        store: any ImportKeyStoring = ImportKeyStore(),
        verifier: @escaping KeyVerifier = KeyVerifiers.anthropic,
        onKeyChanged: @escaping @MainActor () -> Void = {}
    ) {
        self.store = store
        self.verifier = verifier
        self.onKeyChanged = onKeyChanged
    }

    private var normalizedKey: String? {
        APIKeyFormat.normalized(keyInput)
    }

    /// Shown under the field once something has been typed that can't be a key.
    var formatMessage: String? {
        guard !keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return normalizedKey == nil ? Self.formatError : nil
    }

    var canAdd: Bool {
        normalizedKey != nil && state != .verifying && state != .added
    }

    var isVerifying: Bool {
        state == .verifying
    }

    /// Checks the key with Anthropic, then adds it to the list and selects it.
    /// A key that's already listed is selected (and marked as the person's own) without a check.
    func add() async {
        guard let key = normalizedKey, canAdd else { return }

        if store.entry(matching: key) != nil {
            save(key)
            return
        }

        state = .verifying
        let result: Result<Void, AnthropicAPIService.APIError>
        do {
            try await verifier(key)
            result = .success(())
        } catch {
            result = .failure(error)
        }

        // Editing the key during the check already set the state back to editing.
        guard state == .verifying, normalizedKey == key else { return }
        // Leaving the screen cancels the check: go back to editing so the button
        // works again if the person returns.
        guard !Task.isCancelled else {
            state = .editing
            return
        }
        switch result {
        case .success:
            save(key)
        case .failure(let error):
            state = .failed(SharedKeyMessages.addOwnKeyFailure(error))
        }
    }

    private func save(_ key: String) {
        do {
            try store.add(key, source: .own)
        } catch {
            state = .failed("Couldn't save the key. \(error.localizedDescription)")
            return
        }
        keyInput = ""
        state = .added
        onKeyChanged()
    }
}
