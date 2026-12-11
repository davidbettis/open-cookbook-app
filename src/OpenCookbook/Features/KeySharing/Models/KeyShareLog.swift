//
//  KeyShareLog.swift
//  OpenCookbook
//
//  The owner's record of who they've sent keys to. Holds no secrets.
//

import Foundation

struct KeyShareLogEntry: Codable, Identifiable, Equatable, Sendable {
    enum Status: String, Codable, Sendable {
        /// Sent; the person hasn't opened it yet.
        case waiting
        /// The person accepted it, and the invitation was deleted.
        case received
        /// Nobody accepted it within its lifetime, and it was deleted.
        case expired
    }

    let id: UUID
    let recordName: String
    let shareRecordName: String
    /// The email address or phone number the owner typed.
    let recipient: String
    /// The name on the recipient's Apple Account, once they accept.
    var recipientName: String?
    let maskedKey: String
    let fingerprint: String
    let createdAt: Date
    let expiresAt: Date
    var status: Status
    /// The invitation link, so it can be sent again or shown as a QR code. The
    /// link alone grants nothing: only the invited Apple Account can open it.
    /// `nil` for invitations saved before links were kept, until iCloud fills it in.
    var shareURL: URL? = nil

    var displayName: String {
        recipientName ?? recipient
    }
}

/// Stored as one JSON value under `keyShareLog`, newest first.
@MainActor
struct KeyShareLog {
    static let defaultsKey = "keyShareLog"
    static let lastCleanupKey = "keyShareLastCleanup"

    let defaults: any DataDefaults

    init(defaults: any DataDefaults = UserDefaults.standard) {
        self.defaults = defaults
    }

    func entries() -> [KeyShareLogEntry] {
        guard let data = defaults.data(forKey: Self.defaultsKey),
              let entries = try? JSONDecoder().decode([KeyShareLogEntry].self, from: data) else {
            return []
        }
        return entries
    }

    func add(_ entry: KeyShareLogEntry) {
        save([entry] + entries().filter { $0.id != entry.id })
    }

    func update(_ entry: KeyShareLogEntry) {
        save(entries().map { $0.id == entry.id ? entry : $0 })
    }

    func remove(id: UUID) {
        save(entries().filter { $0.id != id })
    }

    /// Who this key was already sent to, if it was sent to someone other than `recipient`.
    func otherRecipient(ofKeyWithFingerprint fingerprint: String, excluding recipient: String) -> String? {
        let normalized = Self.normalize(recipient)
        return entries()
            .first { $0.fingerprint == fingerprint && Self.normalize($0.recipient) != normalized }?
            .displayName
    }

    /// When the app last tried a launch cleanup, successful or not.
    var lastCleanup: Date? {
        get {
            defaults.data(forKey: Self.lastCleanupKey).flatMap { try? JSONDecoder().decode(Date.self, from: $0) }
        }
        nonmutating set {
            defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.lastCleanupKey)
        }
    }

    private func save(_ entries: [KeyShareLogEntry]) {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }

    private static func normalize(_ handle: String) -> String {
        let trimmed = handle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.contains("@") ? trimmed : trimmed.filter { $0.isNumber }
    }
}
