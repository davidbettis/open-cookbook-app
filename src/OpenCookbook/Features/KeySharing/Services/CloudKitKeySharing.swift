//
//  CloudKitKeySharing.swift
//  OpenCookbook
//
//  Delivers an import key to one invited person through a CloudKit share
//

import CloudKit
import Foundation
import os.log

private let logger = Logger(subsystem: "com.opencookbook", category: "KeySharing")

/// A share someone sent to this person, waiting for them to review it.
/// Held in memory only.
struct IncomingShare: Identifiable {
    let id = UUID()
    let metadata: CKShare.Metadata

    /// The sharer's name from their iCloud account, falling back to the share's title.
    var ownerName: String? {
        if let components = metadata.ownerIdentity.nameComponents {
            let name = PersonNameComponentsFormatter().string(from: components)
            if !name.isEmpty { return name }
        }
        return nil
    }

    var title: String? {
        metadata.share[CKShare.SystemFieldKey.title] as? String
    }
}

/// One of the owner's invitations, as CloudKit reports it.
struct OutgoingShare: Identifiable, Sendable {
    struct Invitee: Sendable, Hashable {
        let name: String
        let status: String
    }

    let id: String
    let title: String
    let created: Date?
    let invitees: [Invitee]

    init(share: CKShare) {
        id = share.recordID.recordName
        title = (share[CKShare.SystemFieldKey.title] as? String) ?? "Untitled"
        created = share.creationDate
        invitees = share.participants
            .filter { $0.role != .owner }
            .map { participant in
                let identity = participant.userIdentity
                let name = identity.nameComponents.map { PersonNameComponentsFormatter().string(from: $0) }
                    .flatMap { $0.isEmpty ? nil : $0 }
                    ?? identity.lookupInfo?.emailAddress
                    ?? identity.lookupInfo?.phoneNumber
                    ?? "Unknown"
                let status = switch participant.acceptanceStatus {
                case .pending: "pending"
                case .accepted: "accepted"
                case .removed: "removed"
                default: "unknown"
                }
                return Invitee(name: name, status: status)
            }
    }
}

/// The contents of a shared-key record.
struct SharedKeyRecordContents: Sendable {
    let key: String
    let from: String?
    let version: Int
    let provider: String
    let expiresAt: Date?
}

enum KeyShareError: LocalizedError, Equatable {
    case noAccount
    case unavailable
    case network
    case unsupported
    case saveFailed
    case recipientNotFound

    var errorDescription: String? {
        switch self {
        case .noAccount: return "Sign in to iCloud in Settings to share or receive a key."
        case .unavailable: return "This invitation isn't available. It may have been canceled, or sent to a different Apple Account."
        case .network: return "Couldn't reach iCloud. Check your connection and try again."
        case .unsupported: return "This invitation can't be used with this version of Open Cookbook. Update the app and try again."
        case .saveFailed: return "Couldn't create the invitation. Check your connection and try again."
        case .recipientNotFound: return "Couldn't find an Apple Account for that email address or phone number. Use the one they sign in to iCloud with."
        }
    }

    static func from(_ error: Error) -> KeyShareError {
        guard let ckError = error as? CKError else { return .network }
        switch ckError.code {
        case .notAuthenticated:
            return .noAccount
        case .unknownItem, .zoneNotFound, .participantMayNeedVerification, .alreadyShared, .tooManyParticipants:
            return .unavailable
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
            return .network
        default:
            return .saveFailed
        }
    }
}

/// Everything that touches CloudKit for key sharing. Holds no state of its own,
/// so it isn't tied to an actor and can be used from a share sheet's export handler.
struct CloudKitKeySharing: Sendable {
    static let containerID = "iCloud.com.opencookbook.OpenCookbook"
    static let zoneName = "KeyShares"
    static let recordType = "SharedImportKey"
    static let currentVersion = 1
    static let invitationLifetime: TimeInterval = 7 * 24 * 60 * 60

    enum Field {
        static let key = "key"            // encryptedValues
        static let from = "from"          // encryptedValues
        static let version = "version"
        static let provider = "provider"
        static let expiresAt = "expiresAt"
    }

    let container: CKContainer

    init(container: CKContainer = CKContainer(identifier: CloudKitKeySharing.containerID)) {
        self.container = container
    }

    static var zoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
    }

    /// Only the people the owner invites can open the share, and only to read it.
    static var allowedSharingOptions: CKAllowedSharingOptions {
        CKAllowedSharingOptions(
            allowedParticipantPermissionOptions: .readOnly,
            allowedParticipantAccessOptions: .specifiedRecipientsOnly
        )
    }

    func accountAvailable() async -> Bool {
        (try? await container.accountStatus()) == .available
    }

    // MARK: - Owner

    /// Saves the key as an encrypted record in the owner's private database and
    /// shares that record. The share admits no one until people are invited.
    func createShare(key: String, from: String?) async throws(KeyShareError) -> CKShare {
        let database = container.privateCloudDatabase
        do {
            _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: Self.zoneID)], deleting: [])

            let record = CKRecord(
                recordType: Self.recordType,
                recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: Self.zoneID)
            )
            record.encryptedValues[Field.key] = key
            if let from {
                record.encryptedValues[Field.from] = from
            }
            record[Field.version] = Self.currentVersion
            record[Field.provider] = "claude"
            record[Field.expiresAt] = Date().addingTimeInterval(Self.invitationLifetime)

            let share = CKShare(rootRecord: record)
            share[CKShare.SystemFieldKey.title] = from.map { "Recipe import from \($0)" } ?? "Recipe import"
            share.publicPermission = .none

            let (results, _) = try await database.modifyRecords(saving: [record, share], deleting: [])
            for (_, result) in results {
                if case .failure(let error) = result { throw error }
            }
            logger.info("Created a key share")
            return share
        } catch {
            logger.error("Couldn't create a key share: \(KeyShareError.from(error).logLabel, privacy: .public)")
            throw KeyShareError.from(error)
        }
    }

    /// Creates the share and adds one person to it, read-only, before anything is
    /// sent. The returned link only works for that person's Apple Account, whatever
    /// app carries it.
    func createShare(key: String, from: String?, inviting recipient: CKUserIdentity.LookupInfo) async throws(KeyShareError) -> URL {
        guard let participant = await findParticipant(recipient) else {
            throw .recipientNotFound
        }

        let share = try await createShare(key: key, from: from)
        participant.permission = .readOnly
        share.addParticipant(participant)
        do {
            let (results, _) = try await container.privateCloudDatabase.modifyRecords(saving: [share], deleting: [])
            for (_, result) in results {
                if case .failure(let error) = result { throw error }
            }
        } catch {
            logger.error("Couldn't add the recipient to a key share: \(KeyShareError.from(error).logLabel, privacy: .public)")
            throw KeyShareError.from(error)
        }
        guard let url = share.url else { throw KeyShareError.saveFailed }
        logger.info("Created a key share for one invited person")
        return url
    }

    /// Looks up the Apple Account for an email address or phone number.
    /// Uses the operation API because the async form needs iOS 26.
    private func findParticipant(_ lookup: CKUserIdentity.LookupInfo) async -> CKShare.Participant? {
        await withCheckedContinuation { continuation in
            let operation = CKFetchShareParticipantsOperation(userIdentityLookupInfos: [lookup])
            let found = ParticipantBox()
            operation.perShareParticipantResultBlock = { _, result in
                if case .success(let participant) = result {
                    found.value = participant
                }
            }
            operation.fetchShareParticipantsResultBlock = { _ in
                continuation.resume(returning: found.value)
            }
            container.add(operation)
        }
    }

    /// Reads an email address or phone number as Apple Account lookup info.
    static func lookupInfo(for handle: String) -> CKUserIdentity.LookupInfo? {
        let trimmed = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains("@") {
            return CKUserIdentity.LookupInfo(emailAddress: trimmed)
        }
        let digits = trimmed.filter { $0.isNumber || $0 == "+" }
        return digits.count >= 7 ? CKUserIdentity.LookupInfo(phoneNumber: digits) : nil
    }

    /// Deletes every record in the owner's KeyShares zone, which also ends their shares.
    func deleteAllOutgoing() async throws(KeyShareError) {
        do {
            _ = try await container.privateCloudDatabase.modifyRecordZones(saving: [], deleting: [Self.zoneID])
        } catch let error as CKError where error.code == .zoneNotFound {
            return
        } catch {
            throw KeyShareError.from(error)
        }
    }

    /// The owner's invitations and where each invited person stands.
    func outgoingShares() async throws(KeyShareError) -> [OutgoingShare] {
        var shares: [OutgoingShare] = []
        var token: CKServerChangeToken?
        do {
            var moreComing = true
            while moreComing {
                let changes = try await container.privateCloudDatabase.recordZoneChanges(inZoneWith: Self.zoneID, since: token)
                for (_, result) in changes.modificationResultsByID {
                    guard case .success(let modification) = result,
                          let share = modification.record as? CKShare else { continue }
                    shares.append(OutgoingShare(share: share))
                }
                token = changes.changeToken
                moreComing = changes.moreComing
            }
        } catch let error as CKError where error.code == .zoneNotFound {
            return []
        } catch {
            throw KeyShareError.from(error)
        }
        return shares.sorted { ($0.created ?? .distantPast) > ($1.created ?? .distantPast) }
    }

    // MARK: - Recipient

    /// Tries to read the record before accepting the share. Returns nil when
    /// CloudKit doesn't provide it before acceptance.
    func previewBeforeAccepting(_ share: IncomingShare) async -> SharedKeyRecordContents? {
        guard let url = share.metadata.share.url else { return nil }
        return await withCheckedContinuation { continuation in
            let operation = CKFetchShareMetadataOperation(shareURLs: [url])
            operation.shouldFetchRootRecord = true
            let found = ContentsBox()
            operation.perShareMetadataResultBlock = { _, result in
                if case .success(let metadata) = result, let root = metadata.rootRecord {
                    found.value = try? Self.decode(root)
                }
            }
            operation.fetchShareMetadataResultBlock = { _ in
                continuation.resume(returning: found.value)
            }
            container.add(operation)
        }
    }

    /// Accepts the share and reads the key from its root record.
    func receive(_ share: IncomingShare) async throws(KeyShareError) -> SharedKeyRecordContents {
        do {
            _ = try await container.accept(share.metadata)
            let record = try await container.sharedCloudDatabase.record(for: share.metadata.hierarchicalRootRecordID ?? share.metadata.share.recordID)
            return try Self.decode(record)
        } catch let error as KeyShareError {
            throw error
        } catch {
            logger.error("Couldn't receive a key share: \(KeyShareError.from(error).logLabel, privacy: .public)")
            throw KeyShareError.from(error)
        }
    }

    /// Undoes this person's acceptance of the share. They stay invited, so the
    /// same link can be accepted again; only the owner can end that.
    /// Best effort: failures are logged and returned for the caller to show or ignore.
    @discardableResult
    func leave(_ share: IncomingShare) async -> KeyShareError? {
        do {
            _ = try await container.sharedCloudDatabase.deleteRecord(withID: share.metadata.share.recordID)
            logger.info("Left a key share")
            return nil
        } catch {
            let mapped = KeyShareError.from(error)
            logger.error("Couldn't leave a key share: \(mapped.logLabel, privacy: .public)")
            return mapped
        }
    }

    static func decode(_ record: CKRecord) throws(KeyShareError) -> SharedKeyRecordContents {
        guard record.recordType == recordType,
              let key = record.encryptedValues[Field.key] as? String else {
            throw .unsupported
        }
        let version = (record[Field.version] as? Int) ?? 0
        guard version >= 1, version <= currentVersion else { throw .unsupported }
        return SharedKeyRecordContents(
            key: key,
            from: record.encryptedValues[Field.from] as? String,
            version: version,
            provider: (record[Field.provider] as? String) ?? "",
            expiresAt: record[Field.expiresAt] as? Date
        )
    }
}

/// Carries a result out of CloudKit's operation callbacks, which run in order on one queue.
private final class ContentsBox: @unchecked Sendable {
    var value: SharedKeyRecordContents?
}

private final class ParticipantBox: @unchecked Sendable {
    var value: CKShare.Participant?
}

private extension KeyShareError {
    /// A short, secret-free label for logs.
    var logLabel: String {
        switch self {
        case .noAccount: return "no account"
        case .unavailable: return "unavailable"
        case .network: return "network"
        case .unsupported: return "unsupported"
        case .saveFailed: return "save failed"
        case .recipientNotFound: return "recipient not found"
        }
    }
}
