//
//  OpenInvitationViewModelTests.swift
//  OpenCookbookTests
//
//  Tests for OpenInvitationViewModel and invitation link parsing
//

import Foundation
import Testing
@testable import OpenCookbook

@MainActor
@Suite("OpenInvitationViewModel Tests")
struct OpenInvitationViewModelTests {
    static let link = "https://www.icloud.com/share/0abcDEF123#Recipe_import"

    @Test("Finds the link alone, inside a message, or without www or https", arguments: [
        link,
        "I've shared recipe import with you. Open this link: \(link) Thanks!",
        "icloud.com/share/0abcDEF123",
        "http://www.icloud.com/share/0abcDEF123"
    ])
    func findsLink(text: String) throws {
        let url = try #require(CloudKitKeySharing.invitationURL(in: text))
        #expect(url.scheme == "https")
        #expect(url.host == "www.icloud.com")
        #expect(url.path == "/share/0abcDEF123")
    }

    @Test("Ignores links that aren't iCloud shares", arguments: [
        "",
        "hello",
        "https://www.icloud.com/share/",
        "https://www.icloud.com/photos/0abc",
        "https://evil.example.com/share/0abc",
        "https://www.icloud.com.evil.example/share/0abc"
    ])
    func ignoresOtherLinks(text: String) {
        #expect(CloudKitKeySharing.invitationURL(in: text) == nil)
    }

    @Test("Text without a link shows a hint and can't be opened")
    func hint() {
        let vm = OpenInvitationViewModel(sharing: FakeKeySharing())
        #expect(vm.linkError == nil)
        #expect(!vm.canOpen)
        vm.linkInput = "not a link"
        #expect(vm.linkError == OpenInvitationViewModel.linkHint)
        #expect(!vm.canOpen)
    }

    @Test("Opening a link presents the invitation")
    func opens() async throws {
        let sharing = FakeKeySharing()
        let vm = OpenInvitationViewModel(sharing: sharing)
        vm.linkInput = "Open this: \(Self.link)"
        await vm.open()
        #expect(vm.openedShare?.ownerName == "David Bettis")
        #expect(vm.state == .editing)
        #expect(sharing.openedURLs.first?.path == "/share/0abcDEF123")
    }

    @Test("A link that can't be opened says why", arguments: [
        (KeyShareError.unavailable, "This invitation isn't available. It may have been canceled, already used, or sent to a different Apple Account."),
        (KeyShareError.notKeyInvitation, "This link isn't an Open Cookbook invitation."),
        (KeyShareError.network, "Couldn't reach iCloud. Check your connection and try again.")
    ])
    func fails(error: KeyShareError, message: String) async {
        let sharing = FakeKeySharing()
        sharing.linkedShare = nil
        sharing.openError = error
        let vm = OpenInvitationViewModel(sharing: sharing)
        vm.linkInput = Self.link
        await vm.open()
        #expect(vm.openedShare == nil)
        #expect(vm.state == .failed(message))

        vm.linkInput = Self.link + " "
        #expect(vm.state == .editing)
    }
}
