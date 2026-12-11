//
//  AnthropicAPIServiceTests.swift
//  OpenCookbookTests
//
//  Tests for AnthropicAPIService
//

import Foundation
import Testing
@testable import OpenCookbook

@MainActor
@Suite("AnthropicAPIService Tests")
struct AnthropicAPIServiceTests {

    @Test("ClaudeModel offers Haiku, Sonnet and Opus")
    func modelFamilies() {
        #expect(AnthropicAPIService.ClaudeModel.allCases == [.haiku, .sonnet, .opus])
        #expect(AnthropicAPIService.ClaudeModel.haiku.displayName == "Haiku (fastest)")
        #expect(AnthropicAPIService.ClaudeModel.sonnet.displayName == "Sonnet (balanced)")
        #expect(AnthropicAPIService.ClaudeModel.opus.displayName == "Opus (most capable)")
        #expect(AnthropicAPIService.ClaudeModel.defaultModel == .sonnet)
    }

    @Test("ClaudeModel falls back to the newest versions this build knows")
    func modelFallbackIDs() {
        #expect(AnthropicAPIService.ClaudeModel.haiku.fallbackID == "claude-haiku-5-5")
        #expect(AnthropicAPIService.ClaudeModel.sonnet.fallbackID == "claude-sonnet-5-5")
        #expect(AnthropicAPIService.ClaudeModel.opus.fallbackID == "claude-opus-5-5")
        for model in AnthropicAPIService.ClaudeModel.allCases {
            #expect(model.fallbackID.hasPrefix(model.idPrefix))
        }
    }

    @Test("Sonnet and Opus fetch with dynamic filtering; Haiku uses the basic tool")
    func webFetchToolTypes() {
        #expect(AnthropicAPIService.ClaudeModel.haiku.webFetchToolType == "web_fetch_20250910")
        #expect(AnthropicAPIService.ClaudeModel.sonnet.webFetchToolType == "web_fetch_20260209")
        #expect(AnthropicAPIService.ClaudeModel.opus.webFetchToolType == "web_fetch_20260209")
    }

    @Test("Stored settings from earlier builds map to a family", arguments: [
        ("haiku", AnthropicAPIService.ClaudeModel.haiku),
        ("sonnet", .sonnet),
        ("opus", .opus),
        ("claude-haiku-4-5-20251001", .haiku),
        ("claude-sonnet-4-6", .sonnet),
        ("claude-opus-4-6", .opus),
        ("", .sonnet),
        ("something-else", .sonnet)
    ])
    func storedValueMapping(stored: String, expected: AnthropicAPIService.ClaudeModel) {
        #expect(AnthropicAPIService.ClaudeModel(storedValue: stored) == expected)
    }

    @Test("Image syntax stripped from response")
    func stripImageSyntax() {
        let input = "# Recipe\n![photo](https://example.com/img.jpg)\n- *1 cup* flour"
        let cleaned = AnthropicAPIService.stripImageSyntax(input)
        #expect(!cleaned.contains("!["))
        #expect(cleaned.contains("- *1 cup* flour"))
    }

    @Test("Image syntax stripped preserves surrounding text")
    func stripImageSyntaxPreservesText() {
        let input = "Some text ![alt](url) more text"
        let cleaned = AnthropicAPIService.stripImageSyntax(input)
        #expect(cleaned == "Some text  more text")
    }

    @Test("No image syntax unchanged")
    func noImageSyntaxUnchanged() {
        let input = "# Recipe\n- *1 cup* flour"
        let cleaned = AnthropicAPIService.stripImageSyntax(input)
        #expect(cleaned == input)
    }

    @Test("Prompt includes URL")
    func promptContainsURL() {
        let prompt = AnthropicAPIService.buildPrompt(url: "https://example.com/recipe")
        #expect(prompt.contains("https://example.com/recipe"))
        #expect(prompt.contains("NOT_A_RECIPE"))
    }

    @Test("Prompt includes formatting instructions")
    func promptContainsInstructions() {
        let prompt = AnthropicAPIService.buildPrompt(url: "https://example.com")
        #expect(prompt.contains("H1 heading"))
        #expect(prompt.contains("horizontal rule"))
        #expect(prompt.contains("Italicize quantities"))
    }

    @Test("ClaudeModel is identifiable by raw value")
    func modelIdentifiable() {
        for model in AnthropicAPIService.ClaudeModel.allCases {
            #expect(model.id == model.rawValue)
        }
    }

    // MARK: - Photo Prompt Tests

    @Test("Photo prompt includes formatting instructions")
    func photoPromptContainsInstructions() {
        let prompt = AnthropicAPIService.buildPhotoPrompt()
        #expect(prompt.contains("H1 heading"))
        #expect(prompt.contains("horizontal rule"))
        #expect(prompt.contains("Italicize quantities"))
        #expect(prompt.contains("NOT_A_RECIPE"))
    }

    @Test("Single photo prompt has single-image preamble")
    func singlePhotoPromptPreamble() {
        let prompt = AnthropicAPIService.buildPhotoPrompt(imageCount: 1)
        #expect(prompt.contains("Extract the recipe from this photo"))
        #expect(!prompt.contains("multi-page"))
    }

    @Test("Multi photo prompt has multi-image preamble")
    func multiPhotoPromptPreamble() {
        let prompt = AnthropicAPIService.buildPhotoPrompt(imageCount: 3)
        #expect(prompt.contains("multi-page cookbook spread"))
        #expect(prompt.contains("Combine them into a single complete recipe"))
        #expect(!prompt.contains("Extract the recipe from this photo"))
    }

    @Test("Photo prompt defaults to single image")
    func photoPromptDefaultsSingle() {
        let prompt = AnthropicAPIService.buildPhotoPrompt()
        #expect(prompt.contains("Extract the recipe from this photo"))
    }

    @Test("Photo prompt does not contain URL-related text")
    func photoPromptNoURL() {
        let prompt = AnthropicAPIService.buildPhotoPrompt()
        #expect(!prompt.contains("Fetch the following URL"))
    }

    @Test("Website and photo prompts share formatting instructions")
    func sharedInstructions() {
        let websitePrompt = AnthropicAPIService.buildPrompt(url: "https://example.com")
        let photoPrompt = AnthropicAPIService.buildPhotoPrompt()
        let shared = AnthropicAPIService.recipeExtractionInstructions(tagPrompt: "")
        // Both should contain the shared extraction instructions
        #expect(websitePrompt.contains(shared))
        #expect(photoPrompt.contains(shared))
    }

    @Test("imageTooLarge error has correct description")
    func imageTooLargeError() {
        let error = AnthropicAPIService.APIError.imageTooLarge
        #expect(error.errorDescription?.contains("too large") == true)
    }

    // MARK: - Error mapping

    /// The exact message the API returned for a workspace over its spend limit (2026-11-30).
    static let workspaceLimitMessage = "You have reached your specified workspace API usage limits. You will regain access on 2026-12-01 at 00:00 UTC."

    @Test("401 maps to invalidAPIKey")
    func mapUnauthorized() {
        #expect(AnthropicAPIService.mapError(statusCode: 401, message: "invalid x-api-key") == .invalidAPIKey)
    }

    @Test("429 maps to rateLimited")
    func mapRateLimited() {
        #expect(AnthropicAPIService.mapError(statusCode: 429, message: "") == .rateLimited)
    }

    @Test("400 with the workspace limit message maps to usageLimitReached")
    func mapWorkspaceLimit() {
        let error = AnthropicAPIService.mapError(statusCode: 400, message: Self.workspaceLimitMessage)
        #expect(error == .usageLimitReached(message: Self.workspaceLimitMessage))
    }

    @Test("400 with a credit balance message maps to usageLimitReached")
    func mapCreditBalance() {
        let error = AnthropicAPIService.mapError(statusCode: 400, message: "Your Credit Balance is too low to access the Anthropic API.")
        #expect(error == .usageLimitReached(message: ""))
    }

    @Test("402 billing errors map to usageLimitReached")
    func mapBillingError() {
        let error = AnthropicAPIService.mapError(statusCode: 402, message: "Your account has insufficient credit.")
        #expect(error == .usageLimitReached(message: ""))
    }

    @Test("Other errors keep their status", arguments: [
        (400, "messages: field required"),
        (403, "You have reached your specified workspace API usage limits."),
        (500, "Internal server error"),
        (529, "Overloaded")
    ])
    func mapOtherErrors(statusCode: Int, message: String) {
        #expect(AnthropicAPIService.mapError(statusCode: statusCode, message: message)
            == .invalidResponse(statusCode: statusCode, message: message))
    }

    @Test("usageLimitReached has a description")
    func usageLimitDescription() {
        #expect(AnthropicAPIService.APIError.usageLimitReached(message: "x").errorDescription
            == "Your Anthropic account has reached its usage or credit limit. Check your plan in the Claude Console.")
    }

    // MARK: - Reading replies

    static func reply(stop: String, text: String = "# Soup\n\n---\n\n- *1* onion") -> [String: Any] {
        ["stop_reason": stop, "content": [["type": "text", "text": text]]]
    }

    @Test("A finished reply gives the recipe text")
    func finishedReply() throws {
        #expect(try AnthropicAPIService.recipeText(fromReply: Self.reply(stop: "end_turn"))?.hasPrefix("# Soup") == true)
    }

    @Test("A reply cut off at the length limit is an error, not a short recipe")
    func cutOffReply() {
        #expect(throws: AnthropicAPIService.APIError.tooLong) {
            try AnthropicAPIService.recipeText(fromReply: Self.reply(stop: "max_tokens"))
        }
    }

    @Test("A paused reply asks to be continued rather than returning its partial text")
    func pausedReply() throws {
        #expect(try AnthropicAPIService.recipeText(fromReply: Self.reply(stop: "pause_turn", text: "I'll fetch that page.")) == nil)
    }

    @Test("Refusals and non-recipes are still reported")
    func refusalAndNotARecipe() {
        #expect(throws: AnthropicAPIService.APIError.refused) {
            try AnthropicAPIService.recipeText(fromReply: Self.reply(stop: "refusal"))
        }
        #expect(throws: AnthropicAPIService.APIError.notARecipe) {
            try AnthropicAPIService.recipeText(fromReply: Self.reply(stop: "end_turn", text: "NOT_A_RECIPE"))
        }
    }
}
