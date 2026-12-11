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

/// Everything that touches CloudKit for key sharing.
struct CloudKitKeySharing: Sendable {
    static let containerID = "iCloud.com.opencookbook.OpenCookbook"
    static let zoneName = "KeyShares"
    static let recordType = "SharedImportKey"
    static let currentVersion = 1
    static let invitationLifetime: TimeInterval = 7 * 24 * 60 * 60

    enum Field {
        static let key = "key"            // encryptedValues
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

    /// Finds an iCloud share link in pasted text, such as a whole message.
    static func invitationURL(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for match in detector.matches(in: text, range: range) {
            guard let url = match.url,
                  var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  ["http", "https"].contains(components.scheme?.lowercased()),
                  let host = components.host?.lowercased(),
                  host == "icloud.com" || host == "www.icloud.com",
                  components.path.hasPrefix("/share/"),
                  components.path.count > "/share/".count else { continue }
            components.scheme = "https"
            components.host = "www.icloud.com"
            if let normalized = components.url { return normalized }
        }
        return nil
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
            version: version,
            provider: (record[Field.provider] as? String) ?? "",
            expiresAt: record[Field.expiresAt] as? Date
        )
    }
}

extension CloudKitKeySharing: KeySharing {
    func accountAvailable() async -> Bool {
        (try? await container.accountStatus()) == .available
    }

    // MARK: - Owner

    func createShare(key: String, inviting recipient: CKUserIdentity.LookupInfo) async throws(KeyShareError) -> CreatedShare {
        // Looking up a phone number that isn't on an Apple Account still succeeds:
        // CloudKit then asks whoever opens the link to prove they own that number.
        guard let participant = await findParticipant(recipient) else {
            throw .recipientNotFound
        }
        let database = container.privateCloudDatabase
        do {
            _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: Self.zoneID)], deleting: [])

            let record = CKRecord(
                recordType: Self.recordType,
                recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: Self.zoneID)
            )
            record.encryptedValues[Field.key] = key
            record[Field.version] = Self.currentVersion
            record[Field.provider] = "claude"
            record[Field.expiresAt] = Date().addingTimeInterval(Self.invitationLifetime)

            let share = CKShare(rootRecord: record)
            share[CKShare.SystemFieldKey.title] = "Recipe import"
            share.publicPermission = .none
            participant.permission = .readOnly
            share.addParticipant(participant)

            let (results, _) = try await database.modifyRecords(saving: [record, share], deleting: [])
            for (_, result) in results {
                if case .failure(let error) = result { throw error }
            }
            guard let url = share.url else { throw KeyShareError.saveFailed }
            logger.info("Created a key share for one invited person")
            return CreatedShare(
                url: url,
                recordName: record.recordID.recordName,
                shareRecordName: share.recordID.recordName
            )
        } catch {
            var mapped = KeyShareError.from(error)
            if mapped == .unexpected { mapped = .saveFailed }
            logger.error("Couldn't create a key share: \(mapped.logLabel, privacy: .public) [\(KeyShareError.diagnostic(error), privacy: .public)]")
            throw mapped
        }
    }

    func outgoingShares() async throws(KeyShareError) -> [OutgoingShare] {
        var roots: [CKRecord] = []
        var shares: [CKRecord.ID: CKShare] = [:]
        var token: CKServerChangeToken?
        do {
            var moreComing = true
            while moreComing {
                let changes = try await container.privateCloudDatabase.recordZoneChanges(inZoneWith: Self.zoneID, since: token)
                for (_, result) in changes.modificationResultsByID {
                    guard case .success(let modification) = result else { continue }
                    if let share = modification.record as? CKShare {
                        shares[share.recordID] = share
                    } else if modification.record.recordType == Self.recordType {
                        roots.append(modification.record)
                    }
                }
                token = changes.changeToken
                moreComing = changes.moreComing
            }
        } catch let error as CKError where error.code == .zoneNotFound {
            return []
        } catch {
            logger.error("Couldn't list key shares: [\(KeyShareError.diagnostic(error), privacy: .public)]")
            throw KeyShareError.from(error)
        }

        return roots.compactMap { root in
            guard let shareID = root.share?.recordID else { return nil }
            return OutgoingShare(
                recordName: root.recordID.recordName,
                shareRecordName: shareID.recordName,
                expiresAt: root[Field.expiresAt] as? Date,
                invitees: shares[shareID].map(Self.invitees) ?? [],
                url: shares[shareID]?.url
            )
        }
    }

    func deleteShare(recordName: String, shareRecordName: String) async throws(KeyShareError) {
        let ids = [recordName, shareRecordName].map { CKRecord.ID(recordName: $0, zoneID: Self.zoneID) }
        do {
            _ = try await container.privateCloudDatabase.modifyRecords(saving: [], deleting: ids)
            logger.info("Deleted a key share")
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            return
        } catch {
            logger.error("Couldn't delete a key share: [\(KeyShareError.diagnostic(error), privacy: .public)]")
            throw KeyShareError.from(error)
        }
    }

    // MARK: - Recipient

    func incomingShare(from url: URL) async throws(KeyShareError) -> IncomingShare {
        let result: Result<CKShare.Metadata, Error> = await withCheckedContinuation { continuation in
            let operation = CKFetchShareMetadataOperation(shareURLs: [url])
            let found = ResultBox<Result<CKShare.Metadata, Error>>()
            operation.perShareMetadataResultBlock = { _, result in
                found.value = result
            }
            operation.fetchShareMetadataResultBlock = { result in
                if case .failure(let error) = result, found.value == nil {
                    found.value = .failure(error)
                }
                continuation.resume(returning: found.value ?? .failure(KeyShareError.unavailable))
            }
            container.add(operation)
        }
        switch result {
        case .success(let metadata):
            guard metadata.share.recordID.zoneID.zoneName == Self.zoneName else {
                throw .notKeyInvitation
            }
            return IncomingShare(metadata: metadata)
        case .failure(let error):
            let mapped = KeyShareError.from(error)
            logger.error("Couldn't open an invitation link: \(mapped.logLabel, privacy: .public) [\(KeyShareError.diagnostic(error), privacy: .public)]")
            throw mapped
        }
    }

    func preview(_ share: IncomingShare) async -> SharedKeyRecordContents? {
        guard let url = share.metadata?.share.url else { return nil }
        return await withCheckedContinuation { continuation in
            let operation = CKFetchShareMetadataOperation(shareURLs: [url])
            operation.shouldFetchRootRecord = true
            let found = ResultBox<SharedKeyRecordContents>()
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

    func receive(_ share: IncomingShare) async throws(KeyShareError) -> SharedKeyRecordContents {
        guard let metadata = share.metadata else { throw .unavailable }
        var step = "accept"
        do {
            _ = try await container.accept(metadata)
            step = "fetch"
            let rootID = metadata.hierarchicalRootRecordID ?? metadata.share.recordID
            let record = try await container.sharedCloudDatabase.record(for: rootID)
            step = "decode"
            return try Self.decode(record)
        } catch {
            let mapped = KeyShareError.from(error)
            logger.error("Couldn't receive a key share at \(step, privacy: .public): \(mapped.logLabel, privacy: .public) [\(KeyShareError.diagnostic(error), privacy: .public)]")
            throw mapped
        }
    }

    // MARK: - Private

    /// Looks up the Apple Account for an email address or phone number.
    /// Uses the operation API because the async form needs iOS 26.
    private func findParticipant(_ lookup: CKUserIdentity.LookupInfo) async -> CKShare.Participant? {
        await withCheckedContinuation { continuation in
            let operation = CKFetchShareParticipantsOperation(userIdentityLookupInfos: [lookup])
            let found = ResultBox<CKShare.Participant>()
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

    private static func invitees(of share: CKShare) -> [OutgoingShare.Invitee] {
        share.participants
            .filter { $0.role != .owner }
            .map { participant in
                let identity = participant.userIdentity
                let formatted = identity.nameComponents.map { PersonNameComponentsFormatter().string(from: $0) }
                let name = (formatted?.isEmpty == false ? formatted : nil)
                    ?? identity.lookupInfo?.emailAddress
                    ?? identity.lookupInfo?.phoneNumber
                    ?? "Someone"
                let status: OutgoingShare.Invitee.Status = switch participant.acceptanceStatus {
                case .pending: .pending
                case .accepted: .accepted
                case .removed: .removed
                default: .unknown
                }
                return OutgoingShare.Invitee(name: name, status: status)
            }
    }
}

/// Carries a result out of CloudKit's operation callbacks, which run in order on one queue.
private final class ResultBox<Value>: @unchecked Sendable {
    var value: Value?
}
