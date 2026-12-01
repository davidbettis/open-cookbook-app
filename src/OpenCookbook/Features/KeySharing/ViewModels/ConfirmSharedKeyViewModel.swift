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
        /// Waiting for the person to add the key.
        case review
        /// This key is already in the list.
        case alreadyAdded
        case verifying
        case saved
        case failed(String)
    }

    /// The `@AppStorage` key SettingsView uses for the import provider picker.
    static let importProviderDefaultsKey = "importProvider"

    let payload: SharedKeyPayload
    /// The key imports use now, if it's a different one. Adding this key selects it instead.
    let currentSelection: ImportKeyEntry?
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

        let existing = store.entry(matching: payload.key)
        let selected = store.selectedEntry()
        state = existing == nil ? .review : .alreadyAdded
        currentSelection = selected?.id == existing?.id ? nil : selected
    }

    var headline: String {
        if let from = payload.from {
            return "\(from) is sharing recipe import with you"
        }
        return "Someone is sharing recipe import with you"
    }

    var confirmTitle: String {
        "Add Key"
    }

    /// Says which key imports will stop using, when adding this one changes that.
    var selectionNote: String? {
        guard let currentSelection, state != .saved else { return nil }
        return "Imports will use this key instead of \(currentSelection.displayName) (\(currentSelection.maskedKey)). You can switch back in Settings."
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
            try store.add(payload.key, source: .shared(from: payload.from))
        } catch {
            state = .failed("Couldn't save the key. \(error.localizedDescription)")
            return
        }

        // Shared keys are Claude keys; the person's model choice is left alone.
        defaults.set(SharedKeyPayload.Provider.claude.rawValue, forKey: Self.importProviderDefaultsKey)
        onKeyChanged()
        state = .saved
    }

    /// The key is already in the list: select it and refresh who shared it.
    func finishAlreadyAdded() {
        guard state == .alreadyAdded,
              let existing = store.entry(matching: payload.key) else {
            return
        }
        let source = ImportKeyEntry.Source.shared(from: payload.from)
        guard existing.source != source || store.selectedEntry()?.id != existing.id else { return }
        do {
            // The key is already listed, so this only updates the entry and selects it.
            try store.add(payload.key, source: source)
            onKeyChanged()
        } catch {
            // Nothing is written to the Keychain for a listed key, so this can't fail in practice.
        }
    }
}
