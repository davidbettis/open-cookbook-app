//
//  ShareImportKeyViewModel.swift
//  OpenCookbook
//
//  Sends an owner's capped workspace key to one person through iCloud
//

import Foundation
import Observation

@MainActor
@Observable
final class ShareImportKeyViewModel {
    enum State: Equatable {
        case editing
        /// Checking the key, then creating the invitation.
        case working
        /// The invitation exists; the owner can send its link.
        case ready(CreatedShare)
        case failed(String)
    }

    static let checklistItems = [
        "I created a workspace for this person in the Claude Console.",
        "I set a monthly spending limit on that workspace.",
        "I created a new key in that workspace."
    ]
    static let keyFormatMessage = "That doesn't look like a Claude API key. Keys start with \"\(APIKeyFormat.prefix)\"."

    /// One flag per checklist item. Not remembered: the owner confirms each time.
    var checklist = Array(repeating: false, count: ShareImportKeyViewModel.checklistItems.count)

    /// The recipient's email address or phone number, the one they use with Apple.
    var recipientInput = "" {
        didSet { if recipientInput != oldValue { discardInvitation() } }
    }

    /// The key being shared. Held in memory only and cleared when the screen closes.
    var keyInput = "" {
        didSet { if keyInput != oldValue { discardInvitation() } }
    }

    private(set) var state: State = .editing
    /// Nil until checked.
    private(set) var isAccountAvailable: Bool?
    var showOwnKeyConfirmation = false

    @ObservationIgnored private let store: any ImportKeyStoring
    @ObservationIgnored private let verifier: KeyVerifier
    @ObservationIgnored private let sharing: any KeySharing
    @ObservationIgnored private let log: KeyShareLog
    @ObservationIgnored private let now: () -> Date

    init(
        store: any ImportKeyStoring = ImportKeyStore(),
        verifier: @escaping KeyVerifier = KeyVerifiers.anthropic,
        sharing: any KeySharing = CloudKitKeySharing(),
        log: KeyShareLog = KeyShareLog(),
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.verifier = verifier
        self.sharing = sharing
        self.log = log
        self.now = now
    }

    // MARK: - Derived state

    var isChecklistComplete: Bool {
        !checklist.contains(false)
    }

    private var normalizedKey: String? {
        APIKeyFormat.normalized(keyInput)
    }

    private var recipientLookup: String? {
        CloudKitKeySharing.lookupInfo(for: recipientInput) == nil ? nil : recipientInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Inline error for a key that can't be right. Nil while the field is empty.
    var keyFormatError: String? {
        guard !keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return normalizedKey == nil ? Self.keyFormatMessage : nil
    }

    var recipientError: String? {
        guard !recipientInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return recipientLookup == nil ? "Enter an email address or phone number." : nil
    }

    /// Who this key was already sent to, when it's going to someone else now.
    var duplicateRecipient: String? {
        guard let key = normalizedKey, let recipient = recipientLookup else { return nil }
        return log.otherRecipient(ofKeyWithFingerprint: ImportKeyStore.fingerprint(of: key), excluding: recipient)
    }

    var canCreate: Bool {
        isChecklistComplete && recipientLookup != nil && normalizedKey != nil
            && isAccountAvailable != false && state != .working
    }

    var readyShare: CreatedShare? {
        if case .ready(let share) = state { return share }
        return nil
    }

    // MARK: - Actions

    func checkAccount() async {
        isAccountAvailable = await sharing.accountAvailable()
    }

    /// Checks the key and creates the invitation. Asks first if this is a key the app uses.
    func createInvitation() async {
        guard canCreate, let key = normalizedKey else { return }
        if store.entry(matching: key) != nil {
            showOwnKeyConfirmation = true
            return
        }
        await verifyAndShare(key)
    }

    /// Continues after the owner chose to share a key from their own list.
    func confirmShareOwnKey() async {
        showOwnKeyConfirmation = false
        guard canCreate, let key = normalizedKey else { return }
        await verifyAndShare(key)
    }

    /// Clears the form for the next person, once the link has been sent.
    func startOver() {
        keyInput = ""
        recipientInput = ""
        checklist = checklist.map { _ in false }
        state = .editing
    }

    /// Forgets the key. Call when the screen closes.
    func clear() {
        keyInput = ""
        discardInvitation()
        showOwnKeyConfirmation = false
    }

    // MARK: - Private

    private func verifyAndShare(_ key: String) async {
        guard let recipient = recipientLookup,
              let lookup = CloudKitKeySharing.lookupInfo(for: recipient) else { return }
        state = .working

        do {
            try await verifier(key)
        } catch {
            guard isStillCurrent(key: key, recipient: recipient) else { return }
            state = .failed(SharedKeyMessages.ownerVerifyFailure(error))
            return
        }
        guard isStillCurrent(key: key, recipient: recipient) else { return }

        let created: CreatedShare
        do {
            created = try await sharing.createShare(key: key, inviting: lookup)
        } catch {
            guard isStillCurrent(key: key, recipient: recipient) else { return }
            state = .failed(error.errorDescription ?? "Couldn't create the invitation. Try again.")
            return
        }

        let createdAt = now()
        log.add(KeyShareLogEntry(
            id: UUID(),
            recordName: created.recordName,
            shareRecordName: created.shareRecordName,
            recipient: recipient,
            recipientName: nil,
            maskedKey: APIKeyFormat.masked(key),
            fingerprint: ImportKeyStore.fingerprint(of: key),
            createdAt: createdAt,
            expiresAt: createdAt.addingTimeInterval(CloudKitKeySharing.invitationLifetime),
            status: .waiting
        ))
        // The invitation exists now even if the owner edited the form meanwhile,
        // so it's always shown: otherwise it would wait unseen until it expires.
        state = .ready(created)
    }

    /// Editing the form or closing the screen during the work abandons its result.
    private func isStillCurrent(key: String, recipient: String) -> Bool {
        state == .working && !Task.isCancelled && normalizedKey == key && recipientLookup == recipient
    }

    private func discardInvitation() {
        if state != .working {
            state = .editing
        }
    }
}
