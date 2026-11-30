//
//  SharedKeyRecord.swift
//  OpenCookbook
//
//  Non-secret bookkeeping for a key that someone shared with this device
//

import Foundation

/// Stored in UserDefaults next to a shared key. Holds no secret: the fingerprint
/// is a SHA-256 hash of a high-entropy key.
struct SharedKeyRecord: Codable, Equatable, Sendable {
    let from: String?
    /// Lowercase hex SHA-256 of the shared key. The record only counts while this
    /// matches the key in the Keychain, so it can never describe a different key.
    let keyFingerprint: String
    let addedAt: Date
}

enum SharedKeyStatus: Equatable, Sendable {
    case notShared
    case shared(from: String?)
}
