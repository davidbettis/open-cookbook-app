//
//  ShareAccessViewModelTests.swift
//  OpenCookbookTests
//
//  Tests for ShareAccessViewModel and KeyShareLog
//

import Foundation
import Testing
@testable import OpenCookbook

@MainActor
@Suite("ShareAccessViewModel Tests")
struct ShareAccessViewModelTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let day: TimeInterval = 24 * 60 * 60

    static func entry(_ number: Int, status: KeyShareLogEntry.Status = .waiting, expiresIn: TimeInterval = 6 * day) -> KeyShareLogEntry {
        KeyShareLogEntry(
            id: UUID(),
            recordName: "record-\(number)",
            shareRecordName: "share-\(number)",
            recipient: "person\(number)@example.com",
            recipientName: nil,
            maskedKey: "sk-ant-…000\(number)",
            fingerprint: "fp-\(number)",
            createdAt: now.addingTimeInterval(-day),
            expiresAt: now.addingTimeInterval(expiresIn),
            status: status
        )
    }

    static func outgoing(_ number: Int, status: OutgoingShare.Invitee.Status, expiresIn: TimeInterval = 6 * day) -> OutgoingShare {
        OutgoingShare(
            recordName: "record-\(number)",
            shareRecordName: "share-\(number)",
            expiresAt: now.addingTimeInterval(expiresIn),
            invitees: [.init(name: "Sam Smith", status: status)]
        )
    }

    func make(_ entries: [KeyShareLogEntry], outgoing: [OutgoingShare], lastCleanup: Date? = now) -> (ShareAccessViewModel, FakeKeySharing, KeyShareLog) {
        let log = KeyShareLog(defaults: InMemoryDefaults())
        log.lastCleanup = lastCleanup
        entries.reversed().forEach(log.add)
        let sharing = FakeKeySharing()
        sharing.outgoing = outgoing
        return (ShareAccessViewModel(sharing: sharing, log: log, now: { Self.now }), sharing, log)
    }

    @Test("An accepted invitation is marked received, named, and deleted from iCloud")
    func accepted() async {
        let (vm, sharing, _) = make([Self.entry(1)], outgoing: [Self.outgoing(1, status: .accepted)])
        await vm.refresh()
        #expect(sharing.deleted == ["record-1"])
        #expect(vm.entries.first?.status == .received)
        #expect(vm.entries.first?.displayName == "Sam Smith")
        #expect(vm.hasReceived)
    }

    @Test("A pending invitation is left alone")
    func pending() async {
        let (vm, sharing, _) = make([Self.entry(1)], outgoing: [Self.outgoing(1, status: .pending)])
        await vm.refresh()
        #expect(sharing.deleted.isEmpty)
        #expect(vm.entries.first?.status == .waiting)
        #expect(vm.entries.first?.displayName == "person1@example.com")
    }

    @Test("An expired invitation is deleted and marked expired")
    func expired() async {
        let (vm, sharing, _) = make(
            [Self.entry(1, expiresIn: -Self.day)],
            outgoing: [Self.outgoing(1, status: .pending, expiresIn: -Self.day)]
        )
        await vm.refresh()
        #expect(sharing.deleted == ["record-1"])
        #expect(vm.entries.first?.status == .expired)
    }

    @Test("An invitation gone from iCloud is marked expired only after its lifetime")
    func goneFromICloud() async {
        let (vm, _, _) = make([Self.entry(1), Self.entry(2, expiresIn: -Self.day)], outgoing: [])
        await vm.refresh()
        #expect(vm.entries.map(\.status) == [.waiting, .expired])
    }

    @Test("When iCloud can't be reached, the list still shows")
    func offline() async {
        let (vm, sharing, _) = make([Self.entry(1)], outgoing: [])
        sharing.outgoing = []
        sharing.deleteError = .network
        await vm.refresh()
        #expect(vm.entries.count == 1)
    }

    @Test("At launch, nothing is checked in iCloud unless an invitation is waiting or a week has passed")
    func cleanUpIfDue() async {
        let (idle, idleSharing, _) = make([Self.entry(1, status: .received)], outgoing: [Self.outgoing(1, status: .accepted)],
                                         lastCleanup: Self.now.addingTimeInterval(-6 * Self.day))
        await idle.cleanUpIfDue()
        #expect(idleSharing.listCount == 0)

        let (busy, busySharing, _) = make([Self.entry(1)], outgoing: [Self.outgoing(1, status: .accepted)])
        await busy.cleanUpIfDue()
        #expect(busySharing.listCount == 1)
        #expect(busy.entries.first?.status == .received)
    }

    @Test("After a reinstall, the weekly check deletes expired invitations this device never knew about")
    func weeklyCheck() async {
        for lastCleanup in [nil, Self.now.addingTimeInterval(-7 * Self.day)] {
            let (vm, sharing, log) = make([], outgoing: [
                Self.outgoing(1, status: .pending, expiresIn: -Self.day),
                Self.outgoing(2, status: .pending)
            ], lastCleanup: lastCleanup)
            await vm.cleanUpIfDue()
            #expect(sharing.listCount == 1)
            #expect(sharing.deleted == ["record-1"])
            #expect(log.lastCleanup == Self.now)
        }
    }

    @Test("A failed check is silent and still counts, so it isn't retried every launch")
    func failedCheck() async {
        let (vm, sharing, log) = make([], outgoing: [], lastCleanup: nil)
        sharing.listError = .noAccount
        await vm.cleanUpIfDue()
        #expect(sharing.listCount == 1)
        #expect(vm.errorMessage == nil)
        #expect(log.lastCleanup == Self.now)
    }

    @Test("Another device's invitation is left alone until it expires")
    func otherDevice() async {
        let (vm, sharing, _) = make([Self.entry(1)], outgoing: [
            Self.outgoing(2, status: .accepted),
            Self.outgoing(3, status: .pending),
            Self.outgoing(4, status: .pending, expiresIn: -Self.day)
        ])
        await vm.refresh()
        #expect(sharing.deleted == ["record-4"])
        #expect(vm.entries.count == 1)
    }

    @Test("Cancel deletes the invitation and removes it from the list")
    func cancel() async {
        let entry = Self.entry(1)
        let (vm, sharing, log) = make([entry], outgoing: [Self.outgoing(1, status: .pending)])
        vm.reload()
        await vm.cancel(entry)
        #expect(sharing.deleted == ["record-1"])
        #expect(log.entries().isEmpty)
        #expect(vm.errorMessage == nil)
    }

    @Test("A failed cancel keeps the row and says why")
    func cancelFails() async {
        let entry = Self.entry(1)
        let (vm, sharing, _) = make([entry], outgoing: [])
        sharing.deleteError = .network
        await vm.cancel(entry)
        #expect(vm.entries.count == 1)
        #expect(vm.errorMessage?.hasPrefix("Couldn't cancel the invitation.") == true)
    }

    @Test("Remove takes a finished invitation off the list")
    func remove() {
        let entry = Self.entry(1, status: .received)
        let (vm, _, _) = make([entry], outgoing: [])
        vm.remove(entry)
        #expect(vm.entries.isEmpty)
    }

    @Test("The log finds a key sent to someone else, ignoring case and phone formatting")
    func otherRecipient() {
        let log = KeyShareLog(defaults: InMemoryDefaults())
        log.add(Self.entry(1))
        #expect(log.otherRecipient(ofKeyWithFingerprint: "fp-1", excluding: "PERSON1@example.com") == nil)
        #expect(log.otherRecipient(ofKeyWithFingerprint: "fp-1", excluding: "x@example.com") == "person1@example.com")
        #expect(log.otherRecipient(ofKeyWithFingerprint: "fp-2", excluding: "x@example.com") == nil)
    }

    // MARK: - Invitation links

    @Test("A waiting invitation saved without its link gets it from iCloud")
    func fillsInMissingLink() async throws {
        let link = try #require(URL(string: "https://www.icloud.com/share/abc"))
        var share = Self.outgoing(1, status: .pending)
        share.url = link
        let (vm, _, log) = make([Self.entry(1)], outgoing: [share])
        await vm.refresh()
        #expect(vm.entries.first?.shareURL == link)
        #expect(log.entries().first?.shareURL == link)
    }

    @Test("A link filled in during refresh doesn't stop an expired invitation being cleaned up")
    func fillsInLinkAndStillExpires() async throws {
        var share = Self.outgoing(1, status: .pending, expiresIn: -Self.day)
        share.url = try #require(URL(string: "https://www.icloud.com/share/abc"))
        let (vm, sharing, _) = make([Self.entry(1, expiresIn: -Self.day)], outgoing: [share])
        await vm.refresh()
        #expect(sharing.deleted == ["record-1"])
        #expect(vm.entries.first?.status == .expired)
    }

    @Test("Invitations saved before links were kept still load")
    func decodesEntryWithoutLink() throws {
        let entry = Self.entry(1)
        let encoded = try JSONEncoder().encode([entry])
        var object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [[String: Any]])
        object[0].removeValue(forKey: "shareURL")
        let old = try JSONSerialization.data(withJSONObject: object)

        let decoded = try JSONDecoder().decode([KeyShareLogEntry].self, from: old)
        #expect(decoded.first?.recordName == "record-1")
        #expect(decoded.first?.shareURL == nil)
    }
}
