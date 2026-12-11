//
//  KeyShareModels.swift
//  OpenCookbook
//
//  Values passed between the CloudKit key-sharing service and its view models
//

import CloudKit
import Foundation

/// An invitation the person opened, waiting for them to review it. Held in memory only.
struct IncomingShare: Identifiable {
    let id = UUID()
    /// The sharer's name from their iCloud account.
    let ownerName: String?
    /// The system's description of the share. Nil in tests and previews.
    let metadata: CKShare.Metadata?
    /// True when the person who sent it opened it. iCloud won't let them accept it.
    let isOwnInvitation: Bool

    init(metadata: CKShare.Metadata) {
        self.metadata = metadata
        isOwnInvitation = metadata.participantRole == .owner
        let name = metadata.ownerIdentity.nameComponents.map { PersonNameComponentsFormatter().string(from: $0) }
        ownerName = (name?.isEmpty ?? true) ? nil : name
    }

    #if DEBUG
    init(ownerName: String?, isOwnInvitation: Bool = false) {
        self.ownerName = ownerName
        self.isOwnInvitation = isOwnInvitation
        metadata = nil
    }
    #endif
}

/// What a shared-key record holds.
struct SharedKeyRecordContents: Sendable, Equatable {
    let key: String
    let version: Int
    let provider: String
    let expiresAt: Date?

    func isExpired(now: Date = Date()) -> Bool {
        expiresAt.map { $0 < now } ?? false
    }
}

/// An invitation the owner just created.
struct CreatedShare: Sendable, Equatable {
    let url: URL
    let recordName: String
    let shareRecordName: String
}

/// One of the owner's invitations, as CloudKit reports it.
struct OutgoingShare: Sendable, Equatable {
    struct Invitee: Sendable, Equatable {
        enum Status: Sendable { case pending, accepted, removed, unknown }
        /// The name on their Apple Account, or the email or phone they were invited with.
        let name: String
        let status: Status
    }

    let recordName: String
    let shareRecordName: String
    let expiresAt: Date?
    let invitees: [Invitee]
    /// The invitation link, when iCloud returned the share itself.
    var url: URL? = nil

    /// The invited person, once they've accepted.
    var acceptedInvitee: Invitee? {
        invitees.first { $0.status == .accepted }
    }
}

enum KeyShareError: LocalizedError, Equatable {
    case noAccount
    case unavailable
    case network
    case unsupported
    case expired
    case saveFailed
    case recipientNotFound
    /// An iCloud error with no specific meaning here.
    case unexpected
    /// A share link that isn't for an Open Cookbook key.
    case notKeyInvitation

    var errorDescription: String? {
        switch self {
        case .noAccount: return "Sign in to iCloud in Settings to share or receive a key."
        case .unavailable: return "This invitation isn't available. It may have been canceled, or sent to a different Apple Account."
        case .network: return "Couldn't reach iCloud. Check your connection and try again."
        case .unsupported: return "This invitation can't be used with this version of Open Cookbook. Update the app and try again."
        case .expired: return "This invitation has expired."
        case .saveFailed: return "Couldn't create the invitation. Check your connection and try again."
        case .recipientNotFound: return "Couldn't find an Apple Account for that email address or phone number. Use the one they use with Apple."
        case .unexpected: return "Something went wrong with iCloud. Try again in a moment."
        case .notKeyInvitation: return "This link isn't an Open Cookbook invitation."
        }
    }

    static func from(_ error: Error) -> KeyShareError {
        if let error = error as? KeyShareError { return error }
        guard let ckError = error as? CKError else { return .network }
        switch ckError.code {
        case .notAuthenticated:
            return .noAccount
        case .unknownItem, .zoneNotFound, .participantMayNeedVerification, .alreadyShared, .tooManyParticipants:
            return .unavailable
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
            return .network
        default:
            return .unexpected
        }
    }

    /// The error's domain and code, and its underlying error's, for logs. Holds no secrets.
    static func diagnostic(_ error: Error) -> String {
        let nsError = error as NSError
        var text = "\(nsError.domain) \(nsError.code)"
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            text += " (underlying \(underlying.domain) \(underlying.code))"
        }
        return text
    }

    /// A short, secret-free label for logs.
    var logLabel: String {
        switch self {
        case .noAccount: return "no account"
        case .unavailable: return "unavailable"
        case .network: return "network"
        case .unsupported: return "unsupported"
        case .expired: return "expired"
        case .saveFailed: return "save failed"
        case .recipientNotFound: return "recipient not found"
        case .unexpected: return "unexpected"
        case .notKeyInvitation: return "not a key invitation"
        }
    }
}

/// Key sharing through iCloud, behind a protocol so view models can be tested without it.
@MainActor
protocol KeySharing {
    func accountAvailable() async -> Bool
    /// Saves the key as an encrypted record, shares it with one person (read-only),
    /// and returns the link, which only works for that person's Apple Account.
    func createShare(key: String, inviting recipient: CKUserIdentity.LookupInfo) async throws(KeyShareError) -> CreatedShare
    /// The owner's invitations and where each invited person stands.
    func outgoingShares() async throws(KeyShareError) -> [OutgoingShare]
    /// Deletes an invitation, which ends access to its link.
    func deleteShare(recordName: String, shareRecordName: String) async throws(KeyShareError)
    /// Looks up an invitation from its link, for when the system didn't hand it to the app.
    func incomingShare(from url: URL) async throws(KeyShareError) -> IncomingShare
    /// Reads the record without accepting. Nil when it can't be read yet.
    func preview(_ share: IncomingShare) async -> SharedKeyRecordContents?
    /// Accepts the share, so the owner sees it was received, and reads the record.
    func receive(_ share: IncomingShare) async throws(KeyShareError) -> SharedKeyRecordContents
}
