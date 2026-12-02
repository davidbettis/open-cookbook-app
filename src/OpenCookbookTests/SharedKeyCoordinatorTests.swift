//
//  SharedKeyCoordinatorTests.swift
//  OpenCookbookTests
//
//  Tests for SharedKeyCoordinator link routing
//

import Foundation
import Testing
@testable import OpenCookbook

@MainActor
@Suite("SharedKeyCoordinator Tests")
struct SharedKeyCoordinatorTests {

    static func link(from: String) throws -> URL {
        try SharedKeyPayload(key: APIKeyFormatTests.fakeKey(), from: from).url
    }

    @Test("A valid link is taken and waits for confirmation")
    func validLink() throws {
        let coordinator = SharedKeyCoordinator()
        let url = try Self.link(from: "David")

        #expect(coordinator.handle(url))
        #expect(coordinator.pendingPayload == (try SharedKeyPayload(url: url)))
        #expect(coordinator.linkError == nil)
    }

    @Test("An invalid import-key link is taken and reported")
    func invalidLink() throws {
        let coordinator = SharedKeyCoordinator()
        let url = try #require(URL(string: "opencookbook://import-key?v=1&provider=claude"))

        #expect(coordinator.handle(url))
        #expect(coordinator.pendingPayload == nil)
        #expect(coordinator.linkError == .malformed)
    }

    @Test("Recipe files and other apps' links are left to the caller", arguments: [
        URL(fileURLWithPath: "/tmp/Cookies.recipe.md"),
        URL(string: "https://example.com/recipe")!
    ])
    func otherURLs(url: URL) {
        let coordinator = SharedKeyCoordinator()
        #expect(!coordinator.handle(url))
        #expect(coordinator.pendingPayload == nil)
        #expect(coordinator.linkError == nil)
    }

    @Test("Unknown app links are taken and reported, never treated as files", arguments: [
        URL(string: "opencookbook://something-else")!,
        URL(string: "OpenCookbook://importkey?v=1")!
    ])
    func unknownAppLinks(url: URL) {
        let coordinator = SharedKeyCoordinator()
        #expect(coordinator.handle(url))
        #expect(coordinator.pendingPayload == nil)
        #expect(coordinator.linkError == .notAShareCode)
    }

    @Test("Only the newest host presents")
    func hostStack() {
        let coordinator = SharedKeyCoordinator()
        let root = UUID(), sheet = UUID(), nested = UUID()
        #expect(coordinator.activeHost == nil)

        coordinator.registerHost(root)
        coordinator.registerHost(sheet)
        coordinator.registerHost(nested)
        #expect(coordinator.activeHost == nested)

        coordinator.unregisterHost(nested)
        #expect(coordinator.activeHost == sheet)

        // A host that appears again moves back to the top, and isn't listed twice.
        coordinator.registerHost(root)
        #expect(coordinator.activeHost == root)
        coordinator.unregisterHost(root)
        #expect(coordinator.activeHost == sheet)
        coordinator.unregisterHost(sheet)
        #expect(coordinator.activeHost == nil)
    }

    @Test("A newer link replaces a waiting one")
    func newerLinkReplaces() throws {
        let coordinator = SharedKeyCoordinator()
        _ = coordinator.handle(try Self.link(from: "First"))
        _ = coordinator.handle(try Self.link(from: "Second"))
        #expect(coordinator.pendingPayload?.from == "Second")
    }

    @Test("A valid link clears an earlier error")
    func validLinkClearsError() throws {
        let coordinator = SharedKeyCoordinator()
        _ = coordinator.handle(try #require(URL(string: "opencookbook://import-key?v=9")))
        #expect(coordinator.linkError == .unsupportedVersion(9))

        _ = coordinator.handle(try Self.link(from: "David"))
        #expect(coordinator.linkError == nil)
        #expect(coordinator.pendingPayload != nil)
    }

    @Test("An invalid link keeps a key that is already waiting")
    func invalidLinkKeepsPending() throws {
        let coordinator = SharedKeyCoordinator()
        _ = coordinator.handle(try Self.link(from: "David"))
        _ = coordinator.handle(try #require(URL(string: "opencookbook://import-key")))
        #expect(coordinator.pendingPayload?.from == "David")
        #expect(coordinator.linkError == .malformed)
    }

    @Test("keyDidChange bumps the revision")
    func keyRevision() {
        let coordinator = SharedKeyCoordinator()
        #expect(coordinator.keyRevision == 0)
        coordinator.keyDidChange()
        coordinator.keyDidChange()
        #expect(coordinator.keyRevision == 2)
    }
}
