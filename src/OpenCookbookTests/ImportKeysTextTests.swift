//
//  ImportKeysTextTests.swift
//  OpenCookbookTests
//
//  Tests for the Claude Keys section's footer and remove messages
//

import Foundation
import Testing
@testable import OpenCookbook

@Suite("ImportKeysText Tests")
struct ImportKeysTextTests {
    static func entry(_ source: ImportKeyEntry.Source) -> ImportKeyEntry {
        ImportKeyEntry(id: UUID(), source: source, fingerprint: UUID().uuidString, maskedKey: "sk-ant-…AAAA", addedAt: .now)
    }

    @Test("The footer explains what to do in each state")
    func footer() {
        let own = Self.entry(.own)
        let shared = Self.entry(.shared(from: "David"))
        let anonymous = Self.entry(.shared(from: nil))

        #expect(ImportKeysText.footer(entries: [], selectedID: nil).hasPrefix("Open Cookbook uses Claude"))
        #expect(ImportKeysText.footer(entries: [own], selectedID: nil) == "Tap a key to use it for imports.")
        #expect(ImportKeysText.footer(entries: [own], selectedID: UUID()) == "Tap a key to use it for imports.")
        #expect(ImportKeysText.footer(entries: [own], selectedID: own.id) == "Imports use the checked key. Tap another key to switch.")
        #expect(ImportKeysText.footer(entries: [shared], selectedID: shared.id) == "Imports are billed to David. Tap another key to switch.")
        #expect(ImportKeysText.footer(entries: [anonymous], selectedID: anonymous.id) == "Imports are billed to the person who shared this key. Tap another key to switch.")
    }

    @Test("The remove message says it leaves all devices and what happens to imports")
    func removeMessage() {
        let own = Self.entry(.own)
        let otherOwn = Self.entry(.own)
        let shared = Self.entry(.shared(from: "David"))

        #expect(ImportKeysText.removeMessage(for: shared, entries: [own, shared], selectedID: own.id) == "It's removed from all your devices. You can add it again later.")
        #expect(ImportKeysText.removeMessage(for: own, entries: [own, otherOwn], selectedID: own.id) == "It's removed from all your devices. Imports will switch to your newest own key.")
        #expect(ImportKeysText.removeMessage(for: own, entries: [own, shared], selectedID: own.id) == "It's removed from all your devices. You won't be able to import recipes until you choose another key.")
    }
}
