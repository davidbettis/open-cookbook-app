//
//  RecipeViewHistory.swift
//  OpenCookbook
//
//  When each recipe was last opened on this device, for sorting by Recently Viewed
//

import Foundation
import Observation

@MainActor
@Observable
final class RecipeViewHistory {
    static let shared = RecipeViewHistory()
    static let defaultsKey = "recipeViewHistory"
    /// Enough for any real library; the oldest views are dropped past this.
    static let maxEntries = 1000

    /// Last view date, keyed by file name. File names stay the same when the app is
    /// updated or reinstalled, unlike full paths, which include the app's container.
    private(set) var lastViewed: [String: Date]

    @ObservationIgnored private let defaults: any DataDefaults

    init(defaults: any DataDefaults = UserDefaults.standard) {
        self.defaults = defaults
        lastViewed = defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([String: Date].self, from: $0) } ?? [:]
    }

    func lastViewed(_ recipeFile: RecipeFile) -> Date? {
        lastViewed[recipeFile.filePath.lastPathComponent]
    }

    func recordView(of recipeFile: RecipeFile, at date: Date = Date()) {
        lastViewed[recipeFile.filePath.lastPathComponent] = date
        if lastViewed.count > Self.maxEntries {
            let oldest = lastViewed.sorted { $0.value < $1.value }.prefix(lastViewed.count - Self.maxEntries)
            for (name, _) in oldest { lastViewed.removeValue(forKey: name) }
        }
        defaults.set(try? JSONEncoder().encode(lastViewed), forKey: Self.defaultsKey)
    }
}
