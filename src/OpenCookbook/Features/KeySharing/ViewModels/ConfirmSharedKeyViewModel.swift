//
//  ConfirmSharedKeyViewModel.swift
//  OpenCookbook
//
//  Reviews, verifies, and saves a key someone shared with this device
//

import Foundation
import Observation

@MainActor
@Observable
final class ConfirmSharedKeyViewModel {
    enum State: Equatable {
        /// Waiting for the person to add or replace the key.
        case review
        /// The stored key is already this key.
        case alreadyInstalled
        case verifying
        case saved
        case failed(String)
    }

    /// The `@AppStorage` key SettingsView uses for the import provider picker.
    static let importProviderDefaultsKey = "importProvider"

    let payload: SharedKeyPayload
    /// A different key is stored and will be replaced.
    let replacesExistingKey: Bool
    private(set) var state: State

    /// Called after the stored key changes. Settable so a view can connect it to
    /// the environment's SharedKeyCoordinator once it appears.
    @ObservationIgnored var onKeyChanged: @MainActor () -> Void

    @ObservationIgnored private let store: any ImportKeyStoring
    @ObservationIgnored private let verifier: KeyVerifier
    @ObservationIgnored private let defaults: UserDefaults

    init(
        payload: SharedKeyPayload,
        store: any ImportKeyStoring = ImportKeyStore(),
        verifier: @escaping KeyVerifier = KeyVerifiers.anthropic,
        defaults: UserDefaults = .standard,
        onKeyChanged: @escaping @MainActor () -> Void = {}
    ) {
        self.payload = payload
        self.store = store
        self.verifier = verifier
        self.defaults = defaults
        self.onKeyChanged = onKeyChanged

        let existingKey = (try? store.readKey()) ?? nil
        if existingKey == payload.key {
            state = .alreadyInstalled
            replacesExistingKey = false
        } else {
            state = .review
            replacesExistingKey = !(existingKey ?? "").isEmpty
        }
    }

    var headline: String {
        if let from = payload.from {
            return "\(from) is sharing recipe import with you"
        }
        return "Someone is sharing recipe import with you"
    }

    var confirmTitle: String {
        replacesExistingKey ? "Replace Key" : "Add Key"
    }

    var isVerifying: Bool {
        state == .verifying
    }

    /// Verifies the key, then saves it. Nothing is written unless verification
    /// succeeds and the task wasn't cancelled (for example, the sheet closed).
    func confirm() async {
        switch state {
        case .review, .failed: break
        default: return
        }
        state = .verifying

        do {
            try await verifier(payload.key)
        } catch {
            state = Task.isCancelled
                ? .review
                : .failed(SharedKeyMessages.confirmFailure(error, from: payload.from))
            return
        }

        guard !Task.isCancelled else {
            state = .review
            return
        }

        do {
            try store.saveSharedKey(payload.key, from: payload.from)
        } catch {
            state = .failed("Couldn't save the key. \(error.localizedDescription)")
            return
        }

        // Shared keys are Claude keys; the person's model choice is left alone.
        defaults.set(SharedKeyPayload.Provider.claude.rawValue, forKey: Self.importProviderDefaultsKey)
        onKeyChanged()
        state = .saved
    }

    /// The key is already installed: refresh who shared it if that changed.
    func finishAlreadyInstalled() {
        guard state == .alreadyInstalled,
              store.sharedKeyStatus() != .shared(from: payload.from) else {
            return
        }
        do {
            try store.saveSharedKey(payload.key, from: payload.from)
            onKeyChanged()
        } catch {
            // The key itself is already in place; only the "shared by" label is stale.
        }
    }
}
