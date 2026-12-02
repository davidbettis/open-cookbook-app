//
//  ImportKeyEntry.swift
//  OpenCookbook
//
//  Non-secret details of one recipe-import key in the person's list
//

import Foundation

/// One key in the list. The key itself lives in the Keychain; this holds only
/// what's safe to keep in UserDefaults.
struct ImportKeyEntry: Codable, Identifiable, Equatable, Sendable {
    enum Source: Codable, Equatable, Sendable {
        /// Entered by the person.
        case own
        /// Shared by someone else, with their name if the code included one.
        case shared(from: String?)
    }

    let id: UUID
    var source: Source
    /// Lowercase hex SHA-256 of the key, to spot the same key added twice.
    let fingerprint: String
    /// "sk-ant-…abcd", so lists can show the key without reading the Keychain.
    let maskedKey: String
    let addedAt: Date

    var isShared: Bool {
        if case .shared = source { return true }
        return false
    }

    /// "My Key", "Shared by David", or "Shared Key".
    var displayName: String {
        switch source {
        case .own: return "My Key"
        case .shared(let from): return from.map { "Shared by \($0)" } ?? "Shared Key"
        }
    }
}

extension ImportKeyEntry {
    /// "Added Dec 1, 2026" for each entry, with the time ("Added Dec 1, 2026 at 3:05 PM")
    /// when another entry was added the same day, so similar keys can be told apart.
    static func addedLabels(
        for entries: [ImportKeyEntry],
        calendar: Calendar = .current
    ) -> [UUID: String] {
        let countsByDay = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.addedAt) }
            .mapValues(\.count)
        return Dictionary(uniqueKeysWithValues: entries.map { entry in
            let sharesDay = (countsByDay[calendar.startOfDay(for: entry.addedAt)] ?? 0) > 1
            let date = entry.addedAt.formatted(date: .abbreviated, time: sharesDay ? .shortened : .omitted)
            return (entry.id, "Added \(date)")
        })
    }
}

/// Everything ImportKeyStore keeps in UserDefaults, stored as one value so the
/// list and the selection can't get out of step.
struct ImportKeyList: Codable, Equatable, Sendable {
    var entries: [ImportKeyEntry] = []
    var selectedID: UUID?
}
