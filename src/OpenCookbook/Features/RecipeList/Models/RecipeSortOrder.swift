//
//  RecipeSortOrder.swift
//  OpenCookbook
//
//  The orders the library can be sorted in
//

import Foundation

enum RecipeSortOrder: String, CaseIterable, Identifiable {
    case name
    case recentlyViewed
    case recentlyEdited

    static let defaultsKey = "librarySortOrder"

    var id: Self { self }

    var title: String {
        switch self {
        case .name: return "Name"
        case .recentlyViewed: return "Recently Viewed"
        case .recentlyEdited: return "Recently Edited"
        }
    }

    /// The recipes in this order. Newest first for the date orders; recipes with
    /// no date (never viewed, or the date couldn't be read) come last, by name.
    func sorted(_ recipes: [RecipeFile], lastViewed: (RecipeFile) -> Date?) -> [RecipeFile] {
        let byName: (RecipeFile, RecipeFile) -> Bool = {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
        switch self {
        case .name:
            return recipes.sorted(by: byName)
        case .recentlyViewed:
            return Self.newestFirst(recipes, date: lastViewed, tieBreak: byName)
        case .recentlyEdited:
            // The file's modification date: set by any edit, here, on another
            // device or in another app. A new recipe counts as just edited.
            return Self.newestFirst(recipes, date: \.fileModifiedDate, tieBreak: byName)
        }
    }

    private static func newestFirst(
        _ recipes: [RecipeFile],
        date: (RecipeFile) -> Date?,
        tieBreak: (RecipeFile, RecipeFile) -> Bool
    ) -> [RecipeFile] {
        // Look each date up once, not on every comparison.
        recipes.map { ($0, date($0)) }
            .sorted { lhs, rhs in
                switch (lhs.1, rhs.1) {
                case let (l?, r?) where l != r: return l > r
                case (_?, nil): return true
                case (nil, _?): return false
                default: return tieBreak(lhs.0, rhs.0)
                }
            }
            .map(\.0)
    }
}
