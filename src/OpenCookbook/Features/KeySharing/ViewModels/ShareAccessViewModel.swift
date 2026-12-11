//
//  ShareAccessViewModel.swift
//  OpenCookbook
//
//  The owner's list of invitations, kept in step with iCloud
//

import Foundation
import Observation

@MainActor
@Observable
final class ShareAccessViewModel {
    private(set) var entries: [KeyShareLogEntry] = []
    private(set) var errorMessage: String?

    @ObservationIgnored private let sharing: any KeySharing
    @ObservationIgnored private let log: KeyShareLog
    @ObservationIgnored private let now: () -> Date

    init(
        sharing: any KeySharing = CloudKitKeySharing(),
        log: KeyShareLog = KeyShareLog(),
        now: @escaping () -> Date = Date.init
    ) {
        self.sharing = sharing
        self.log = log
        self.now = now
    }

    var hasReceived: Bool {
        entries.contains { $0.status == .received }
    }

    func reload() {
        entries = log.entries()
    }

    /// How often to check iCloud when nothing is waiting, to catch invitations
    /// this device doesn't know about (sent before a reinstall, or from a device
    /// that's gone) and delete them once they've expired.
    static let cleanupInterval: TimeInterval = 7 * 24 * 60 * 60

    /// Run when the app starts or comes back. Checks iCloud if an invitation is
    /// waiting, or if a week has passed since the last try. Never blocks the app,
    /// and failures are silent: the attempt is recorded either way, so a person
    /// without iCloud isn't checked on every launch.
    func cleanUpIfDue() async {
        reload()
        let isWaiting = entries.contains { $0.status == .waiting }
        let isDue = log.lastCleanup.map { now().timeIntervalSince($0) >= Self.cleanupInterval } ?? true
        guard isWaiting || isDue else { return }
        log.lastCleanup = now()
        await refresh()
    }

    /// Checks each invitation in iCloud. An accepted invitation is marked received
    /// and deleted, so its link stops working; an expired one is deleted too.
    func refresh() async {
        reload()
        let outgoing: [OutgoingShare]
        do {
            outgoing = try await sharing.outgoingShares()
        } catch {
            // Offline or signed out: keep showing what's known.
            return
        }

        for share in outgoing {
            var entry = log.entries().first { $0.recordName == share.recordName }
            let isExpired = share.expiresAt.map { $0 < now() } ?? false
            guard entry != nil || isExpired else {
                // Sent from another device on this account. Leave it for that device,
                // so it can mark the invitation received; only clean it up once expired.
                continue
            }
            if var filled = entry, filled.status == .waiting, filled.shareURL == nil, let url = share.url {
                // Saved before links were kept: fill it in so it can be sent again.
                filled.shareURL = url
                log.update(filled)
                entry = filled
            }
            if let invitee = share.acceptedInvitee {
                // If the delete fails, the share is still listed next time and is retried.
                try? await sharing.deleteShare(recordName: share.recordName, shareRecordName: share.shareRecordName)
                if var entry {
                    entry.status = .received
                    entry.recipientName = invitee.name
                    log.update(entry)
                }
            } else if isExpired {
                try? await sharing.deleteShare(recordName: share.recordName, shareRecordName: share.shareRecordName)
                if var entry, entry.status == .waiting {
                    entry.status = .expired
                    log.update(entry)
                }
            }
        }

        // Invitations that are gone from iCloud and past their lifetime.
        let listed = Set(outgoing.map(\.recordName))
        for var entry in log.entries() where entry.status == .waiting
            && !listed.contains(entry.recordName) && entry.expiresAt < now() {
            entry.status = .expired
            log.update(entry)
        }
        reload()
    }

    /// Deletes an invitation that hasn't been accepted, so its link stops working.
    func cancel(_ entry: KeyShareLogEntry) async {
        do {
            try await sharing.deleteShare(recordName: entry.recordName, shareRecordName: entry.shareRecordName)
            log.remove(id: entry.id)
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't cancel the invitation. \(error.errorDescription ?? "Try again.")"
        }
        reload()
    }

    /// Removes a finished invitation from the list. It's already gone from iCloud.
    func remove(_ entry: KeyShareLogEntry) {
        log.remove(id: entry.id)
        reload()
    }
}
