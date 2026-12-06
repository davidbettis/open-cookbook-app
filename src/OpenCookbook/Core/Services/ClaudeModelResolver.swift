//
//  ClaudeModelResolver.swift
//  OpenCookbook
//
//  Finds the newest version of each Claude model family, so imports move to a
//  new Haiku, Sonnet or Opus without an app update
//

import Foundation

@MainActor
struct ClaudeModelResolver {
    typealias ClaudeModel = AnthropicAPIService.ClaudeModel
    /// Returns the model IDs the key can use, newest first.
    typealias ListModels = @MainActor (_ apiKey: String) async throws -> [String]

    static let cacheKey = "claudeModelVersions"
    /// How long a check of the Models API lasts before the next import checks again.
    static let refreshInterval: TimeInterval = 24 * 60 * 60

    /// The newest ID found for each family, and when the Models API was checked.
    struct Cache: Codable, Equatable {
        var ids: [String: String]
        var checkedAt: Date
    }

    private let defaults: any DataDefaults
    private let now: () -> Date
    private let listModels: ListModels

    init(
        defaults: any DataDefaults = UserDefaults.standard,
        now: @escaping () -> Date = Date.init,
        listModels: @escaping ListModels = { apiKey in
            try await AnthropicAPIService().listModelIDs(apiKey: apiKey)
        }
    ) {
        self.defaults = defaults
        self.now = now
        self.listModels = listModels
    }

    /// The ID of the family's newest version. Checks the Models API at most once
    /// a day; if the check fails, uses the last answer, or the version this
    /// build knows about.
    func modelID(for model: ClaudeModel, apiKey: String) async -> String {
        var cache = loadCache()
        if cache.map({ now().timeIntervalSince($0.checkedAt) >= Self.refreshInterval }) ?? true,
           let ids = try? await listModels(apiKey) {
            let fresh = Cache(ids: Self.newestIDs(in: ids), checkedAt: now())
            save(fresh)
            cache = fresh
        }
        return cache?.ids[model.rawValue] ?? model.fallbackID
    }

    /// The first ID of each family in a newest-first list.
    static func newestIDs(in ids: [String]) -> [String: String] {
        var newest: [String: String] = [:]
        for id in ids {
            for model in ClaudeModel.allCases where id.hasPrefix(model.idPrefix) && newest[model.rawValue] == nil {
                newest[model.rawValue] = id
            }
        }
        return newest
    }

    private func loadCache() -> Cache? {
        defaults.data(forKey: Self.cacheKey).flatMap { try? JSONDecoder().decode(Cache.self, from: $0) }
    }

    private func save(_ cache: Cache) {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        defaults.set(data, forKey: Self.cacheKey)
    }
}
