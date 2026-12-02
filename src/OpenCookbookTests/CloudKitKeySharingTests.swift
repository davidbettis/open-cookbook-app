//
//  CloudKitKeySharingTests.swift
//  OpenCookbookTests
//
//  Tests for the parts of CloudKit key sharing that don't need iCloud
//

import CloudKit
import Foundation
import Testing
@testable import OpenCookbook

@Suite("CloudKitKeySharing Tests")
struct CloudKitKeySharingTests {
    typealias Field = CloudKitKeySharing.Field

    static func record(type: String = CloudKitKeySharing.recordType, version: Int? = 1, key: String? = "secret") -> CKRecord {
        let record = CKRecord(
            recordType: type,
            recordID: CKRecord.ID(recordName: "test", zoneID: CloudKitKeySharing.zoneID)
        )
        if let key { record.encryptedValues[Field.key] = key }
        record.encryptedValues[Field.from] = "David"
        if let version { record[Field.version] = version }
        record[Field.provider] = "claude"
        record[Field.expiresAt] = Date(timeIntervalSince1970: 1_000)
        return record
    }

    @Test("A current record decodes")
    func decodesRecord() throws {
        let contents = try CloudKitKeySharing.decode(Self.record())
        #expect(contents.key == "secret")
        #expect(contents.from == "David")
        #expect(contents.version == 1)
        #expect(contents.provider == "claude")
        #expect(contents.expiresAt == Date(timeIntervalSince1970: 1_000))
    }

    @Test("Records this version can't use are refused", arguments: [
        record(type: "SomethingElse"),
        record(version: 2),
        record(version: nil),
        record(key: nil)
    ])
    func refusesUnsupported(record: CKRecord) {
        #expect(throws: KeyShareError.unsupported) {
            try CloudKitKeySharing.decode(record)
        }
    }

    @Test("CloudKit errors map to what the person can do about them")
    func mapsErrors() {
        #expect(KeyShareError.from(CKError(.notAuthenticated)) == .noAccount)
        #expect(KeyShareError.from(CKError(.unknownItem)) == .unavailable)
        #expect(KeyShareError.from(CKError(.participantMayNeedVerification)) == .unavailable)
        #expect(KeyShareError.from(CKError(.networkUnavailable)) == .network)
        #expect(KeyShareError.from(CKError(.quotaExceeded)) == .saveFailed)
        #expect(KeyShareError.from(URLError(.notConnectedToInternet)) == .network)
    }

    @Test("An email address or phone number becomes Apple Account lookup info")
    func lookupInfo() {
        #expect(CloudKitKeySharing.lookupInfo(for: "  sam@example.com ")?.emailAddress == "sam@example.com")
        #expect(CloudKitKeySharing.lookupInfo(for: "+1 (555) 010-2030")?.phoneNumber == "+15550102030")
        #expect(CloudKitKeySharing.lookupInfo(for: "") == nil)
        #expect(CloudKitKeySharing.lookupInfo(for: "sam") == nil)
        #expect(CloudKitKeySharing.lookupInfo(for: "12345") == nil)
    }

    @Test("Invitations only admit invited people, read-only")
    func sharingOptions() {
        let options = CloudKitKeySharing.allowedSharingOptions
        #expect(options.allowedParticipantAccessOptions == .specifiedRecipientsOnly)
        #expect(options.allowedParticipantPermissionOptions == .readOnly)
    }
}
