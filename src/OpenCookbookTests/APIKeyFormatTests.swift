//
//  APIKeyFormatTests.swift
//  OpenCookbookTests
//
//  Tests for APIKeyFormat
//

import Foundation
import Testing
@testable import OpenCookbook

@Suite("APIKeyFormat Tests")
struct APIKeyFormatTests {

    /// A syntactically valid fake key of the given total length.
    static func fakeKey(length: Int = 40, suffix: String = "abcd") -> String {
        let fillCount = length - APIKeyFormat.prefix.count - suffix.count
        return APIKeyFormat.prefix + String(repeating: "x", count: max(fillCount, 0)) + suffix
    }

    @Test("Accepts a normal key unchanged")
    func acceptsNormalKey() {
        let key = Self.fakeKey()
        #expect(APIKeyFormat.normalized(key) == key)
    }

    @Test("Trims surrounding whitespace and newlines")
    func trimsWhitespace() {
        let key = Self.fakeKey()
        #expect(APIKeyFormat.normalized("  \(key)\n") == key)
        #expect(APIKeyFormat.normalized("\t\(key)\r\n") == key)
    }

    @Test("Rejects whitespace inside the key", arguments: [" ", "\t", "\n"])
    func rejectsInternalWhitespace(_ whitespace: String) {
        let key = APIKeyFormat.prefix + "abc" + whitespace + "defghijklmnopqrstuv"
        #expect(APIKeyFormat.normalized(key) == nil)
    }

    @Test("Rejects a missing or wrong prefix", arguments: ["", "abc", "sk-xyz-0123456789abcdef", "SK-ANT-0123456789abcdef"])
    func rejectsWrongPrefix(_ raw: String) {
        #expect(APIKeyFormat.normalized(raw) == nil)
    }

    @Test("Enforces length bounds")
    func lengthBounds() {
        #expect(APIKeyFormat.normalized(Self.fakeKey(length: 19)) == nil)
        #expect(APIKeyFormat.normalized(Self.fakeKey(length: 20)) != nil)
        #expect(APIKeyFormat.normalized(Self.fakeKey(length: 512)) != nil)
        #expect(APIKeyFormat.normalized(Self.fakeKey(length: 513)) == nil)
    }

    @Test("Masks a normal key to prefix and last four")
    func masksNormalKey() {
        #expect(APIKeyFormat.masked(Self.fakeKey(suffix: "pQAA")) == "sk-ant-…pQAA")
    }

    @Test("Fully masks short or unexpected values", arguments: ["", "sk-ant-ab", "abcdefghijklmnop"])
    func masksShortValues(_ raw: String) {
        #expect(APIKeyFormat.masked(raw) == "••••")
    }
}
