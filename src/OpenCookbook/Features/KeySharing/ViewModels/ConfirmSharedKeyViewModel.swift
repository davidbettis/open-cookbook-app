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
    /// The key imports use now, if it's a different one.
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

    /// Says which key imports use now, when this sheet could change that.
    var selectionNote: String? {
        guard let currentSelection else { return nil }
        let current = "\(currentSelection.displayName) (\(currentSelection.maskedKey))"
        switch state {
        case .review, .failed, .verifying:
            return "Imports will use this key instead of \(current). You can switch back in Settings."
        case .alreadyAdded:
            return "Imports use \(current) right now."
        case .saved:
            return nil
        }
    }

    /// The key is already listed and imports already use it, so there's nothing to choose.
    var isAlreadyInUse: Bool {
        state == .alreadyAdded && currentSelection == nil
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

    /// The key is already in the list: use it for imports, and refresh who shared it.
    func useExistingKey() {
        guard state == .alreadyAdded, let existing = store.entry(matching: payload.key) else { return }
        store.updateSharer(id: existing.id, from: payload.from)
        store.select(id: existing.id)
        onKeyChanged()
    }

    /// The key is already in the list, but the person keeps using their current key.
    /// Only who shared it is refreshed; the person's own keys are never relabelled.
    func keepCurrentKey() {
        guard state == .alreadyAdded, let existing = store.entry(matching: payload.key) else { return }
        store.updateSharer(id: existing.id, from: payload.from)
        onKeyChanged()
    }
}
