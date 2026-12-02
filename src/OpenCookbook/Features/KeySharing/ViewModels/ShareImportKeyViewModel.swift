//
//  ShareImportKeyViewModel.swift
//  OpenCookbook
//
//  Turns an owner's capped workspace key into a QR code to share
//

import Foundation
import Observation
import UIKit
import UniformTypeIdentifiers

@MainActor
@Observable
final class ShareImportKeyViewModel {
    enum State: Equatable {
        case editing
        case verifying
        /// The code is ready; the image is in `qrImage`.
        case ready(SharedKeyPayload)
        case failed(String)
    }

    /// Puts a link on the pasteboard.
    typealias PasteboardWriter = @MainActor (URL) -> Void

    static let ownerNameDefaultsKey = "shareKey.ownerName"
    static let ownFormatError = "That doesn't look like a Claude API key. Keys start with \"\(APIKeyFormat.prefix)\"."

    /// The key being shared. Held in memory only and cleared when the screen closes.
    /// Editing it discards any code already made.
    var keyInput = "" {
        didSet {
            if keyInput != oldValue { discardCode() }
        }
    }

    /// The owner's display name, remembered for next time (it isn't secret).
    var fromName: String {
        didSet {
            // Assigning inside didSet doesn't re-run the observer.
            if fromName.count > SharedKeyPayload.maxFromLength {
                fromName = String(fromName.prefix(SharedKeyPayload.maxFromLength))
            }
            defaults.set(fromName, forKey: Self.ownerNameDefaultsKey)
            if fromName != oldValue { discardCode() }
        }
    }

    private(set) var state: State = .editing
    private(set) var qrImage: UIImage?
    /// Covers the code while the app isn't active, so it stays out of the app switcher.
    var isCodeHidden = false
    var showOwnKeyConfirmation = false
    /// Briefly true after Copy Link, for a toast.
    var didCopyLink = false

    @ObservationIgnored private let store: any ImportKeyStoring
    @ObservationIgnored private let verifier: KeyVerifier
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let writePasteboard: PasteboardWriter

    init(
        store: any ImportKeyStoring = ImportKeyStore(),
        verifier: @escaping KeyVerifier = KeyVerifiers.anthropic,
        defaults: UserDefaults = .standard,
        writePasteboard: @escaping PasteboardWriter = ShareImportKeyViewModel.writeToSystemPasteboard
    ) {
        self.store = store
        self.verifier = verifier
        self.defaults = defaults
        self.writePasteboard = writePasteboard
        self.fromName = defaults.string(forKey: Self.ownerNameDefaultsKey) ?? ""
    }

    // MARK: - Derived state

    private var normalizedKey: String? {
        APIKeyFormat.normalized(keyInput)
    }

    /// Inline error for a key that can't be right. Nil while the field is empty.
    var keyFormatError: String? {
        guard !keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return normalizedKey == nil ? Self.ownFormatError : nil
    }

    var canCreate: Bool {
        normalizedKey != nil && state != .verifying
    }

    var readyPayload: SharedKeyPayload? {
        if case .ready(let payload) = state { return payload }
        return nil
    }

    // MARK: - Actions

    /// Checks the key and makes the code. Asks first if this is the app's own key.
    func createCode() async {
        guard let key = normalizedKey, state != .verifying else { return }
        if store.entry(matching: key) != nil {
            showOwnKeyConfirmation = true
            return
        }
        await verifyAndBuild(key)
    }

    /// Continues after the owner chose to share the key this app uses.
    func confirmShareOwnKey() async {
        showOwnKeyConfirmation = false
        guard let key = normalizedKey, state != .verifying else { return }
        await verifyAndBuild(key)
    }

    func copyLink() {
        guard let payload = readyPayload else { return }
        writePasteboard(payload.url)
        didCopyLink = true
    }

    /// Closes the code but keeps the key and name, so the owner can make another.
    func dismissCode() {
        guard readyPayload != nil else { return }
        discardCode()
    }

    /// Forgets the key and the code. Call when the screen closes.
    func clear() {
        keyInput = ""
        discardCode()
        showOwnKeyConfirmation = false
    }

    // MARK: - Private

    private func verifyAndBuild(_ key: String) async {
        state = .verifying

        do {
            try await verifier(key)
        } catch {
            // Editing the key or closing the screen during the check abandons it.
            // A newer check for a different key may be running: drop this result.
            guard state == .verifying, !Task.isCancelled, normalizedKey == key else { return }
            state = .failed(SharedKeyMessages.ownerVerifyFailure(error))
            return
        }
        guard state == .verifying, !Task.isCancelled, normalizedKey == key else { return }

        let payload: SharedKeyPayload
        do {
            payload = try SharedKeyPayload(key: key, from: fromName)
        } catch {
            state = .failed(Self.ownFormatError)
            return
        }
        guard let image = QRCodeService.makeImage(from: payload.url.absoluteString) else {
            state = .failed("Couldn't create the QR code. Try again.")
            return
        }

        qrImage = image
        isCodeHidden = false
        state = .ready(payload)
    }

    private func discardCode() {
        qrImage = nil
        state = .editing
    }

    /// Copies to this device only (no Universal Clipboard) and expires after 2 minutes.
    static let writeToSystemPasteboard: PasteboardWriter = { url in
        UIPasteboard.general.setItems(
            [[UTType.url.identifier: url]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)]
        )
    }
}
