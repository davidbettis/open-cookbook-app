//
//  ClaudeModelResolverTests.swift
//  OpenCookbookTests
//
//  Tests for finding the newest version of each model family
//

import Foundation
import Testing
@testable import OpenCookbook

@MainActor
@Suite("ClaudeModelResolver Tests")
struct ClaudeModelResolverTests {
    /// A Models API answer, newest first.
    static let listed = [
        "claude-fable-6", "claude-opus-6", "claude-sonnet-6",
        "claude-haiku-6", "claude-sonnet-5-5", "claude-opus-5-5",
        "claude-haiku-5-5", "claude-haiku-4-5-20251001"
    ]

    /// Counts calls to the Models API and returns `ids`, or throws when nil.
    final class FakeModelsAPI {
        var ids: [String]?
        var calls = 0
        init(ids: [String]?) { self.ids = ids }

        func list(_ apiKey: String) throws -> [String] {
            calls += 1
            guard let ids else { throw AnthropicAPIService.APIError.networkError(underlying: "offline") }
            return ids
        }
    }

    final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private func resolver(_ api: FakeModelsAPI, defaults: InMemoryDefaults, clock: Clock = Clock()) -> ClaudeModelResolver {
        ClaudeModelResolver(defaults: defaults, now: { clock.now }, listModels: { try api.list($0) })
    }

    @Test("Picks the first listed version of each family")
    func newestIDs() {
        let newest = ClaudeModelResolver.newestIDs(in: Self.listed)
        #expect(newest == ["sonnet": "claude-sonnet-6", "opus": "claude-opus-6", "haiku": "claude-haiku-6"])
    }

    @Test("Uses the newest listed version")
    func usesNewest() async {
        let api = FakeModelsAPI(ids: Self.listed)
        let resolver = resolver(api, defaults: InMemoryDefaults())
        #expect(await resolver.modelID(for: .opus, apiKey: "k") == "claude-opus-6")
        #expect(await resolver.modelID(for: .haiku, apiKey: "k") == "claude-haiku-6")
        #expect(await resolver.modelID(for: .sonnet, apiKey: "k") == "claude-sonnet-6")
    }

    @Test("Checks the Models API at most once a day")
    func cachesForADay() async {
        let api = FakeModelsAPI(ids: Self.listed)
        let clock = Clock()
        let resolver = resolver(api, defaults: InMemoryDefaults(), clock: clock)

        _ = await resolver.modelID(for: .opus, apiKey: "k")
        clock.now += ClaudeModelResolver.refreshInterval - 1
        _ = await resolver.modelID(for: .sonnet, apiKey: "k")
        #expect(api.calls == 1)

        api.ids = ["claude-opus-7"]
        clock.now += 1
        #expect(await resolver.modelID(for: .opus, apiKey: "k") == "claude-opus-7")
        #expect(api.calls == 2)
    }

    @Test("Without an answer, uses the version this build knows")
    func fallsBackWhenOffline() async {
        let api = FakeModelsAPI(ids: nil)
        let resolver = resolver(api, defaults: InMemoryDefaults())
        #expect(await resolver.modelID(for: .opus, apiKey: "k") == "claude-opus-5-5")
        #expect(await resolver.modelID(for: .haiku, apiKey: "k") == "claude-haiku-5-5")
        #expect(await resolver.modelID(for: .sonnet, apiKey: "k") == "claude-sonnet-5-5")
    }

    @Test("A failed check keeps the last answer and tries again next time")
    func keepsLastAnswerOnFailure() async {
        let api = FakeModelsAPI(ids: Self.listed)
        let clock = Clock()
        let resolver = resolver(api, defaults: InMemoryDefaults(), clock: clock)
        _ = await resolver.modelID(for: .opus, apiKey: "k")

        api.ids = nil
        clock.now += ClaudeModelResolver.refreshInterval
        #expect(await resolver.modelID(for: .opus, apiKey: "k") == "claude-opus-6")
        #expect(await resolver.modelID(for: .opus, apiKey: "k") == "claude-opus-6")
        #expect(api.calls == 3)
    }

    @Test("A family missing from the list uses the version this build knows")
    func missingFamily() async {
        let api = FakeModelsAPI(ids: ["claude-haiku-6"])
        let resolver = resolver(api, defaults: InMemoryDefaults())
        #expect(await resolver.modelID(for: .sonnet, apiKey: "k") == "claude-sonnet-5-5")
    }

    @Test("The answer is kept across launches")
    func persists() async {
        let defaults = InMemoryDefaults()
        let clock = Clock()
        _ = await resolver(FakeModelsAPI(ids: Self.listed), defaults: defaults, clock: clock)
            .modelID(for: .opus, apiKey: "k")

        let offline = FakeModelsAPI(ids: nil)
        #expect(await resolver(offline, defaults: defaults, clock: clock).modelID(for: .opus, apiKey: "k") == "claude-opus-6")
        #expect(offline.calls == 0)
    }
}
