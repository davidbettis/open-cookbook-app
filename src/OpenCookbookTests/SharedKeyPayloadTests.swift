//
//  SharedKeyPayloadTests.swift
//  OpenCookbookTests
//
//  Tests for SharedKeyPayload encoding, parsing, sanitizing, and redaction
//

import Foundation
import Testing
@testable import OpenCookbook

@Suite("SharedKeyPayload Tests")
struct SharedKeyPayloadTests {

    static let key = APIKeyFormatTests.fakeKey(suffix: "pQAA")

    /// Builds an import-key URL from raw (already-encoded) query text.
    static func url(_ query: String, scheme: String = "opencookbook", host: String = "import-key") -> URL {
        URL(string: "\(scheme)://\(host)?\(query)")!
    }

    // MARK: - Round trip

    @Test("Round-trips through the URL and string forms", arguments: [
        nil, "David", "Ann & Bob", "a=b+c#d%", "🍳 Chef", "👨‍🍳 Pat", "Zoë"
    ] as [String?])
    func roundTrip(from: String?) throws {
        let payload = try SharedKeyPayload(key: Self.key, from: from)

        let fromURL = try SharedKeyPayload(url: payload.url)
        let fromString = try SharedKeyPayload(string: payload.url.absoluteString)

        #expect(fromURL == payload)
        #expect(fromString == payload)
        #expect(fromURL.from == from)
        #expect(fromURL.key == Self.key)
    }

    @Test("Encodes with the expected shape and parameter order")
    func encodedShape() throws {
        let payload = try SharedKeyPayload(key: Self.key, from: "Ann & Bob")
        #expect(payload.url.absoluteString
            == "opencookbook://import-key?v=1&provider=claude&key=\(Self.key)&from=Ann%20%26%20Bob")
    }

    @Test("Leaves out from when there is no name")
    func omitsFrom() throws {
        let payload = try SharedKeyPayload(key: Self.key, from: nil)
        #expect(!payload.url.absoluteString.contains("from="))
    }

    @Test("Query values use only unreserved characters")
    func onlyUnreservedCharacters() throws {
        let payload = try SharedKeyPayload(key: Self.key, from: "a=b+c#d% é 🍳/?")
        let query = try #require(URLComponents(url: payload.url, resolvingAgainstBaseURL: false)?.percentEncodedQuery)
        let allowed = SharedKeyPayload.unreservedCharacters.union(CharacterSet(charactersIn: "%=&"))
        #expect(query.unicodeScalars.allSatisfy { allowed.contains($0) })
    }

    @Test("Owner init trims the key and rejects bad formats")
    func ownerInit() throws {
        let payload = try SharedKeyPayload(key: "  \(Self.key)\n", from: nil)
        #expect(payload.key == Self.key)
        #expect(throws: SharedKeyError.invalidKeyFormat) {
            try SharedKeyPayload(key: "not-a-key", from: nil)
        }
    }

    // MARK: - Sanitizing from

    @Test("Sanitizes from", arguments: [
        ("  spaced   out  ", "spaced out"),
        ("line\nbreak", "line break"),
        ("tab\there", "tab here"),
        ("\u{202E}evil\u{202C}", "evil"),
        ("a\u{2066}b\u{2069}c", "abc"),
        ("   ", nil),
        ("", nil),
        ("👨‍🍳 Pat", "👨‍🍳 Pat")
    ] as [(String, String?)])
    func sanitizesFrom(raw: String, expected: String?) {
        #expect(SharedKeyPayload.sanitizeFrom(raw) == expected)
    }

    @Test("Truncates from to 40 characters")
    func truncatesFrom() throws {
        let long = String(repeating: "a", count: 41)
        #expect(SharedKeyPayload.sanitizeFrom(long)?.count == 40)

        let parsed = try SharedKeyPayload(url: Self.url("v=1&provider=claude&key=\(Self.key)&from=\(long)"))
        #expect(parsed.from?.count == 40)
    }

    @Test("Truncation never leaves trailing whitespace")
    func truncationTrims() {
        let name = String(repeating: "a", count: 39) + " b"
        #expect(SharedKeyPayload.sanitizeFrom(name) == String(repeating: "a", count: 39))
    }

    // MARK: - Parsing failures

    @Test("Rejects other schemes and hosts")
    func rejectsWrongSchemeOrHost() {
        let query = "v=1&provider=claude&key=\(Self.key)"
        #expect(throws: SharedKeyError.notAShareCode) {
            try SharedKeyPayload(url: Self.url(query, scheme: "https"))
        }
        #expect(throws: SharedKeyError.notAShareCode) {
            try SharedKeyPayload(url: Self.url(query, host: "other"))
        }
        #expect(throws: SharedKeyError.notAShareCode) {
            try SharedKeyPayload(string: "just some text")
        }
    }

    @Test("Rejects missing or invalid required parameters", arguments: [
        "provider=claude&key=KEY",
        "v=1&key=KEY",
        "v=1&provider=claude",
        "v=one&provider=claude&key=KEY",
        "v=0&provider=claude&key=KEY",
        "v=-1&provider=claude&key=KEY",
        "v=1&v=1&provider=claude&key=KEY",
        "v=1&provider=claude&key=KEY&key=KEY",
        "v=1&provider=claude&provider=claude&key=KEY",
        "v=1&provider=claude&key=KEY&from=a&from=b"
    ])
    func rejectsMalformed(query: String) {
        let url = Self.url(query.replacingOccurrences(of: "KEY", with: Self.key))
        #expect(throws: SharedKeyError.malformed) {
            try SharedKeyPayload(url: url)
        }
    }

    @Test("Rejects newer versions")
    func rejectsNewerVersion() {
        #expect(throws: SharedKeyError.unsupportedVersion(2)) {
            try SharedKeyPayload(url: Self.url("v=2&provider=claude&key=\(Self.key)"))
        }
    }

    @Test("Rejects unknown providers")
    func rejectsUnknownProvider() {
        #expect(throws: SharedKeyError.unsupportedProvider("gemini")) {
            try SharedKeyPayload(url: Self.url("v=1&provider=gemini&key=\(Self.key)"))
        }
    }

    @Test("Rejects keys that fail the format check")
    func rejectsBadKey() {
        #expect(throws: SharedKeyError.invalidKeyFormat) {
            try SharedKeyPayload(url: Self.url("v=1&provider=claude&key=sk-ant-short"))
        }
        #expect(throws: SharedKeyError.invalidKeyFormat) {
            try SharedKeyPayload(url: Self.url("v=1&provider=claude&key=sk-ant-has%20a%20space-inside-it"))
        }
    }

    // MARK: - Leniency

    @Test("Ignores unknown parameters")
    func ignoresUnknownParameters() throws {
        let payload = try SharedKeyPayload(url: Self.url("v=1&provider=claude&key=\(Self.key)&model=opus&x=1"))
        #expect(payload.key == Self.key)
    }

    @Test("Accepts an uppercase scheme and host")
    func acceptsUppercaseScheme() throws {
        let payload = try SharedKeyPayload(string: "OPENCOOKBOOK://IMPORT-KEY?v=1&provider=claude&key=\(Self.key)")
        #expect(payload.key == Self.key)
    }

    @Test("Trims whitespace around scanned text")
    func trimsScannedText() throws {
        let payload = try SharedKeyPayload(string: "  opencookbook://import-key?v=1&provider=claude&key=\(Self.key)\n")
        #expect(payload.key == Self.key)
    }

    // MARK: - Routing check

    @Test("isShareKeyURL recognizes only import-key links")
    func isShareKeyURL() {
        #expect(SharedKeyPayload.isShareKeyURL(Self.url("v=1")))
        #expect(SharedKeyPayload.isShareKeyURL(URL(string: "opencookbook://import-key")!))
        #expect(!SharedKeyPayload.isShareKeyURL(URL(fileURLWithPath: "/tmp/Cookies.recipe.md")))
        #expect(!SharedKeyPayload.isShareKeyURL(URL(string: "opencookbook://other?v=1")!))
        #expect(!SharedKeyPayload.isShareKeyURL(URL(string: "https://import-key/?v=1")!))
    }

    // MARK: - Identity

    @Test("Equality ignores the per-instance id")
    func equalityIgnoresID() throws {
        let a = try SharedKeyPayload(key: Self.key, from: "David")
        let b = try SharedKeyPayload(key: Self.key, from: "David")
        #expect(a.id != b.id)
        #expect(a == b)
    }

    // MARK: - Redaction

    @Test("Descriptions never contain the key")
    func redactsKey() throws {
        let payload = try SharedKeyPayload(key: Self.key, from: "David")
        var dumped = ""
        dump(payload, to: &dumped)

        for text in [String(describing: payload), String(reflecting: payload), "\(payload)", dumped] {
            #expect(!text.contains(Self.key))
            #expect(text.contains("sk-ant-…pQAA"))
        }
    }
}
