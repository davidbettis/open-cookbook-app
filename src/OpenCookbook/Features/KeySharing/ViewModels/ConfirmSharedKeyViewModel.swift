//
//  ConfirmSharedKeyViewModel.swift
//  OpenCookbook
//
//  Reviews, verifies, and saves a key someone shared through iCloud
//

import Foundation
import Observation

@MainActor
@Observable
final class ConfirmSharedKeyViewModel {
    enum State: Equatable {
        /// Reading the invitation.
        case loading
        /// Waiting for the person to add the key.
        case review
        /// This key is already in the list.
        case alreadyAdded
        case verifying
        case saved
        /// Something went wrong that trying again might fix.
        case failed(String)
        /// The invitation can't be used: expired, canceled, or not for this account.
        case unavailable(String)
    }

    static let ownInvitationMessage = "You sent this invitation. Open it on the device of the person you sent it to."

    /// The `@AppStorage` key SettingsView uses for the import provider picker.
    static let importProviderDefaultsKey = "importProvider"

    let share: IncomingShare
    private(set) var state: State = .loading
    /// "sk-ant-…abcd", once the invitation has been read.
    private(set) var maskedKey: String?
    /// The key imports use now, if this one would replace it.
    private(set) var currentSelection: ImportKeyEntry?

    /// Called after the stored key changes. Settable so a view can connect it to
    /// the environment's SharedKeyCoordinator once it appears.
    @ObservationIgnored var onKeyChanged: @MainActor () -> Void

    @ObservationIgnored private let store: any ImportKeyStoring
    @ObservationIgnored private let verifier: KeyVerifier
    @ObservationIgnored private let sharing: any KeySharing
    @ObservationIgnored private let defaults: UserDefaults

    init(
        share: IncomingShare,
        store: any ImportKeyStoring = ImportKeyStore(),
        verifier: @escaping KeyVerifier = KeyVerifiers.anthropic,
        sharing: any KeySharing = CloudKitKeySharing(),
        defaults: UserDefaults = .standard,
        onKeyChanged: @escaping @MainActor () -> Void = {}
    ) {
        self.share = share
        self.store = store
        self.verifier = verifier
        self.sharing = sharing
        self.defaults = defaults
        self.onKeyChanged = onKeyChanged
    }

    // MARK: - Text

    var headline: String {
        "\(share.ownerName ?? "Someone") is sharing recipe import with you"
    }

    var billingNote: String {
        "Imports will be billed to \(sharer). They can turn it off at any time."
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
        default:
            return nil
        }
    }

    /// The key is already listed and imports already use it, so there's nothing to choose.
    var isAlreadyInUse: Bool {
        state == .alreadyAdded && currentSelection == nil
    }

    var isBusy: Bool {
        state == .loading || state == .verifying
    }

    private var sharer: String {
        share.ownerName ?? "the person who shared it"
    }

    // MARK: - Actions

    /// Reads the invitation without accepting it, so the sheet can show the key
    /// and whether it's already listed. If it can't be read yet, the key is read
    /// after accepting instead.
    func load() async {
        guard state == .loading else { return }
        guard !share.isOwnInvitation else {
            state = .unavailable(Self.ownInvitationMessage)
            return
        }
        if let contents = await sharing.preview(share) {
            state = classify(contents) ?? .review
        } else {
            state = .review
        }
    }

    /// Accepts the invitation, checks the key with Anthropic, then saves it.
    /// Nothing is written unless the check succeeds and the task wasn't cancelled.
    func confirm() async {
        switch state {
        case .review, .failed: break
        default: return
        }
        state = .verifying

        let contents: SharedKeyRecordContents
        do {
            contents = try await sharing.receive(share)
        } catch {
            state = Task.isCancelled ? .review : unavailableOrFailed(error)
            return
        }
        guard !Task.isCancelled else {
            state = .review
            return
        }
        if let next = classify(contents), next != .review {
            state = next
            return
        }
        guard let key = APIKeyFormat.normalized(contents.key) else {
            state = .unavailable(unsupportedMessage)
            return
        }

        do {
            try await verifier(key)
        } catch {
            state = Task.isCancelled ? .review : .failed(SharedKeyMessages.confirmFailure(error, from: share.ownerName))
            return
        }
        guard !Task.isCancelled else {
            state = .review
            return
        }

        do {
            try store.add(key, source: .shared(from: share.ownerName))
        } catch {
            state = .failed("Couldn't save the key. \(error.localizedDescription)")
            return
        }

        // Shared keys are Claude keys; the person's model choice is left alone.
        defaults.set("claude", forKey: Self.importProviderDefaultsKey)
        onKeyChanged()
        state = .saved
    }

    /// The key is already in the list: use it for imports, and refresh who shared it.
    func useExistingKey() async {
        guard state == .alreadyAdded, let existing = await acceptListedKey() else { return }
        store.updateSharer(id: existing.id, from: share.ownerName)
        store.select(id: existing.id)
        onKeyChanged()
    }

    /// The key is already in the list, but the person keeps using their current key.
    func keepCurrentKey() async {
        guard state == .alreadyAdded, let existing = await acceptListedKey() else { return }
        store.updateSharer(id: existing.id, from: share.ownerName)
        onKeyChanged()
    }

    // MARK: - Private

    /// Works out what to show for an invitation's contents. Nil means it's new
    /// and can be added.
    private func classify(_ contents: SharedKeyRecordContents) -> State? {
        if contents.isExpired() {
            return .unavailable("This invitation has expired. Ask \(sharer) to send a new one.")
        }
        guard let key = APIKeyFormat.normalized(contents.key) else {
            return .unavailable(unsupportedMessage)
        }
        maskedKey = APIKeyFormat.masked(key)

        let existing = store.entry(matching: key)
        let selected = store.selectedEntry()
        currentSelection = selected?.id == existing?.id ? nil : selected
        return existing == nil ? nil : .alreadyAdded
    }

    /// Accepts the invitation, so the owner sees it was received, and returns
    /// the listed entry. Accepting is best effort: the key is already here.
    private func acceptListedKey() async -> ImportKeyEntry? {
        let contents = try? await sharing.receive(share)
        if let key = contents.flatMap({ APIKeyFormat.normalized($0.key) }) {
            return store.entry(matching: key)
        }
        return nil
    }

    private func unavailableOrFailed(_ error: KeyShareError) -> State {
        switch error {
        case .unavailable:
            return .unavailable("This invitation isn't available. It may have been canceled, or sent to a different Apple Account. Ask \(sharer) to send it again.")
        case .expired:
            return .unavailable("This invitation has expired. Ask \(sharer) to send a new one.")
        case .unsupported:
            return .unavailable(unsupportedMessage)
        case .noAccount:
            return .unavailable("Sign in to iCloud in Settings to receive this key.")
        default:
            return .failed(error.errorDescription ?? "Something went wrong. Try again.")
        }
    }

    private var unsupportedMessage: String {
        KeyShareError.unsupported.errorDescription ?? "Update Open Cookbook and try again."
    }
}
