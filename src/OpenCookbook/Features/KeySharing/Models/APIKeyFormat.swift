//
//  APIKeyFormat.swift
//  OpenCookbook
//
//  Format rules for Anthropic API keys used by recipe import
//

import Foundation

/// Lightweight format checks for Anthropic API keys.
///
/// The check is deliberately loose (prefix, no whitespace, sane length) so that a
/// future key format doesn't lock people out. Verifying the key with the API is the
/// real check.
enum APIKeyFormat {
    static let prefix = "sk-ant-"
    static let lengthRange = 20...512

    /// Returns the key with surrounding whitespace removed, or nil if it doesn't
    /// look like an Anthropic API key.
    static func normalized(_ raw: String) -> String? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.hasPrefix(prefix),
              lengthRange.contains(key.count),
              key.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            return nil
        }
        return key
    }

    /// A display form that never reveals the key: "sk-ant-…abcd".
    /// Anything too short to mask safely becomes "••••".
    static func masked(_ key: String) -> String {
        guard key.count >= 12, key.hasPrefix(prefix) else { return "••••" }
        return prefix + "…" + key.suffix(4)
    }
}
