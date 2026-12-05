//
//  OpenInvitationViewModel.swift
//  OpenCookbook
//
//  Opens a shared key invitation from a pasted link, for when tapping the
//  link opened a web page instead of the app
//

import Foundation
import Observation

@MainActor
@Observable
final class OpenInvitationViewModel {
    enum State: Equatable {
        case editing
        case opening
        case failed(String)
    }

    static let linkHint = "Paste the iCloud link from the invitation. It starts with https://www.icloud.com/share/."

    /// The pasted link, or a whole pasted message containing it.
    var linkInput = "" {
        didSet { if linkInput != oldValue, state != .opening { state = .editing } }
    }

    private(set) var state: State = .editing
    /// The invitation, once found. Shown in the confirmation sheet.
    var openedShare: IncomingShare?

    @ObservationIgnored private let sharing: any KeySharing

    init(sharing: any KeySharing = CloudKitKeySharing()) {
        self.sharing = sharing
    }

    private var invitationURL: URL? {
        CloudKitKeySharing.invitationURL(in: linkInput)
    }

    /// Inline error for text that has no invitation link. Nil while the field is empty.
    var linkError: String? {
        guard !linkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return invitationURL == nil ? Self.linkHint : nil
    }

    var canOpen: Bool {
        invitationURL != nil && state != .opening
    }

    func open() async {
        guard canOpen, let url = invitationURL else { return }
        state = .opening
        do {
            let share = try await sharing.incomingShare(from: url)
            guard !Task.isCancelled, invitationURL == url else { return }
            state = .editing
            openedShare = share
        } catch {
            guard !Task.isCancelled, invitationURL == url else { return }
            state = .failed(Self.message(for: error))
        }
    }

    private static func message(for error: KeyShareError) -> String {
        switch error {
        case .unavailable:
            return "This invitation isn't available. It may have been canceled, already used, or sent to a different Apple Account."
        default:
            return error.errorDescription ?? "Couldn't open the invitation. Try again."
        }
    }
}
