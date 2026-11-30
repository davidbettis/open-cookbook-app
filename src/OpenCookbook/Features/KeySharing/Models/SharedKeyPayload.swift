//
//  SharedKeyPayload.swift
//  OpenCookbook
//
//  The contents of a shared import-key QR code / link:
//  opencookbook://import-key?v=1&provider=claude&key=<api-key>&from=<name>
//

import Foundation

/// A shared import key, as encoded in a QR code or `opencookbook://` link.
///
/// Every way of receiving a key (in-app scan, system Camera link, image) parses
/// through this type, so there is exactly one set of rules. The key is never
/// exposed by `description`, `debugDescription`, or `dump()`.
struct SharedKeyPayload: Sendable, Identifiable {
    enum Provider: String, Sendable {
        case claude
    }

    static let scheme = "opencookbook"
    static let host = "import-key"
    static let currentVersion = 1
    static let maxFromLength = 40

    /// Fresh for every received code so `.sheet(item:)` re-presents for a new scan.
    /// Not part of equality.
    let id = UUID()
    let version: Int
    let provider: Provider
    let key: String
    /// Display name of the person sharing the key, already sanitized.
    let from: String?

    var maskedKey: String { APIKeyFormat.masked(key) }

    // MARK: - Creating

    /// Owner side: build a payload from a key the owner pasted in.
    init(key: String, from: String?) throws(SharedKeyError) {
        guard let normalized = APIKeyFormat.normalized(key) else { throw .invalidKeyFormat }
        self.version = Self.currentVersion
        self.provider = .claude
        self.key = normalized
        self.from = Self.sanitizeFrom(from)
    }

    /// Recipient side: parse a link opened by the system or decoded from a QR code.
    init(url: URL) throws(SharedKeyError) {
        guard Self.isShareKeyURL(url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw .notAShareCode
        }
        let items = components.queryItems ?? []

        /// The single value for `name`; a repeated parameter makes the payload ambiguous.
        func value(_ name: String) throws(SharedKeyError) -> String? {
            let matches = items.filter { $0.name == name }
            guard matches.count <= 1 else { throw .malformed }
            return matches.first?.value
        }

        guard let versionString = try value("v"),
              let version = Int(versionString),
              version >= 1 else {
            throw .malformed
        }
        guard version <= Self.currentVersion else { throw .unsupportedVersion(version) }

        guard let providerString = try value("provider") else { throw .malformed }
        guard let provider = Provider(rawValue: providerString) else {
            throw .unsupportedProvider(providerString)
        }

        guard let rawKey = try value("key") else { throw .malformed }
        guard let key = APIKeyFormat.normalized(rawKey) else { throw .invalidKeyFormat }

        let from = try value("from")

        self.version = version
        self.provider = provider
        self.key = key
        self.from = Self.sanitizeFrom(from)
    }

    /// Recipient side: parse text read from a QR code. It must be the link form.
    init(string: String) throws(SharedKeyError) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else { throw .notAShareCode }
        try self.init(url: url)
    }

    // MARK: - Encoding

    /// The link form, which is also the QR code's content.
    var url: URL {
        var parameters: [(String, String)] = [
            ("v", String(version)),
            ("provider", provider.rawValue),
            ("key", key)
        ]
        if let from {
            parameters.append(("from", from))
        }

        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = Self.host
        components.percentEncodedQuery = parameters
            .map { name, value in "\(name)=\(Self.percentEncode(value))" }
            .joined(separator: "&")

        // Force unwrap is safe: the scheme and host are fixed constants, the path is
        // empty, and every query value is percent-encoded to unreserved characters,
        // so URLComponents always produces a URL.
        return components.url!
    }

    /// RFC 3986 unreserved characters. Everything else is percent-encoded, so `+`,
    /// `&`, `=`, `#` and spaces in `from` survive any decoder.
    static let unreservedCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    private static func percentEncode(_ value: String) -> String {
        // addingPercentEncoding only returns nil for invalid UTF-16, which a Swift
        // String can't contain; fall back to an empty value rather than crash.
        value.addingPercentEncoding(withAllowedCharacters: unreservedCharacters) ?? ""
    }

    // MARK: - Helpers

    /// Cheap routing check: is this an import-key link, valid or not?
    static func isShareKeyURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }
        return components.scheme?.lowercased() == scheme
            && components.host?.lowercased() == host
    }

    /// Bidirectional-text controls that could make a name display misleadingly.
    private static let bidiControls: Set<Unicode.Scalar> = Set(
        ([0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E,
          0x2066, 0x2067, 0x2068, 0x2069] as [UInt32]).compactMap { Unicode.Scalar($0) }
    )

    /// Removes bidi controls, turns control characters and newlines into spaces,
    /// collapses whitespace, trims, and limits the length. Empty results become nil.
    static func sanitizeFrom(_ raw: String?) -> String? {
        guard let raw else { return nil }

        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars {
            if bidiControls.contains(scalar) { continue }
            // Only general category Cc: format characters such as the zero-width
            // joiner are needed for emoji sequences.
            if scalar.properties.generalCategory == .control {
                scalars.append(" ")
            } else {
                scalars.append(scalar)
            }
        }

        let collapsed = String(scalars)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        let limited = String(collapsed.prefix(maxFromLength))
            .trimmingCharacters(in: .whitespaces)
        return limited.isEmpty ? nil : limited
    }
}

// MARK: - Equatable

extension SharedKeyPayload: Equatable {
    static func == (lhs: SharedKeyPayload, rhs: SharedKeyPayload) -> Bool {
        lhs.version == rhs.version
            && lhs.provider == rhs.provider
            && lhs.key == rhs.key
            && lhs.from == rhs.from
    }
}

// MARK: - Redacted descriptions

extension SharedKeyPayload: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var description: String {
        "SharedKeyPayload(v\(version), \(provider.rawValue), \(maskedKey), from: \(from ?? "nil"))"
    }

    var debugDescription: String { description }

    var customMirror: Mirror {
        Mirror(self, children: [
            "version": version,
            "provider": provider,
            "key": maskedKey,
            "from": from as Any
        ])
    }
}
