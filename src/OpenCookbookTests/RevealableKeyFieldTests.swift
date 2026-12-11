//
//  RevealableKeyFieldTests.swift
//  OpenCookbookTests
//

import Testing
@testable import OpenCookbook

struct RevealableKeyFieldTests {
    static let key = "sk-ant-api03-abcdef"

    @Test("Deleting the last character clears the whole key")
    func backspaceClears() {
        #expect(RevealableKeyField.applyingEdit(from: Self.key, to: String(Self.key.dropLast())) == "")
    }

    @Test("Deleting from the middle clears the whole key")
    func middleDeleteClears() {
        #expect(RevealableKeyField.applyingEdit(from: Self.key, to: "sk-ant-api03-abef") == "")
    }

    @Test("Typing and pasting are kept as entered")
    func typingKept() {
        #expect(RevealableKeyField.applyingEdit(from: "", to: Self.key) == Self.key)
        #expect(RevealableKeyField.applyingEdit(from: "sk-ant", to: "sk-ant-") == "sk-ant-")
    }

    @Test("Pasting a shorter key over a longer one keeps the new key")
    func shorterPasteKept() {
        #expect(RevealableKeyField.applyingEdit(from: Self.key, to: "sk-ant-xyz") == "sk-ant-xyz")
    }

    @Test("Clearing an empty field stays empty")
    func emptyStaysEmpty() {
        #expect(RevealableKeyField.applyingEdit(from: "", to: "") == "")
    }
}
