//
//  ImportKeyEntry.swift
//  OpenCookbook
//
//  Non-secret details of one recipe-import key in the person's list
//

import Foundation

/// One key in the list: what's safe to show without reading the key itself.
/// Stored alongside the key in its iCloud Keychain item.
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

/// The list as builds before iCloud Keychain kept it in UserDefaults. Read only
/// to move those keys into the vault.
struct ImportKeyList: Codable, Equatable, Sendable {
    var entries: [ImportKeyEntry] = []
    var selectedID: UUID?
    /// The key stored before the list existed has been moved in (or there wasn't one).
    var legacyMigrated = false

    init(entries: [ImportKeyEntry] = [], selectedID: UUID? = nil, legacyMigrated: Bool = false) {
        self.entries = entries
        self.selectedID = selectedID
        self.legacyMigrated = legacyMigrated
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entries = try container.decodeIfPresent([ImportKeyEntry].self, forKey: .entries) ?? []
        selectedID = try container.decodeIfPresent(UUID.self, forKey: .selectedID)
        // Lists saved before this flag existed retry the move; it's harmless when there's nothing to move.
        legacyMigrated = try container.decodeIfPresent(Bool.self, forKey: .legacyMigrated) ?? false
    }
}
