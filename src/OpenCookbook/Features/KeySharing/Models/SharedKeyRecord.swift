//
//  SharedKeyRecord.swift
//  OpenCookbook
//
//  Who shared the single key stored before the key list existed
//

import Foundation

/// Written by builds that stored one key. Read once, during migration to the key
/// list, to tell whether that key was shared and by whom. Holds no secret: the
/// fingerprint is a SHA-256 hash of a high-entropy key.
struct SharedKeyRecord: Codable, Equatable, Sendable {
    let from: String?
    /// Lowercase hex SHA-256 of the shared key. The record only counts while this
    /// matches the legacy key, so it can never describe a different key.
    let keyFingerprint: String
    let addedAt: Date
}
