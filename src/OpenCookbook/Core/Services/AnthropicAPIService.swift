//
//  AnthropicAPIService.swift
//  OpenCookbook
//
//  Anthropic Messages API client for extracting recipes from URLs and photos
//

import Foundation

@MainActor
@Observable
class AnthropicAPIService {
    enum APIError: LocalizedError, Equatable {
        case noAPIKey
        case invalidResponse(statusCode: Int, message: String)
        case decodingError
        case networkError(underlying: String)
        case rateLimited
        case invalidAPIKey
        case notARecipe
        case imageTooLarge
        /// The workspace spend limit or the account's credit is used up.
        case usageLimitReached(message: String)
        /// Claude declined the request.
        case refused
        /// Claude hit the length limit, so the recipe would be cut off.
        case tooLong
        /// Claude paused fetching the page more times than the app will continue it.
        case incomplete

        var errorDescription: String? {
            switch self {
            case .noAPIKey: return "Add a Claude key in Settings to import recipes."
            case .invalidResponse(let code, let message):
                if message.isEmpty {
                    return "Claude had a problem (error \(code)). Try again."
                }
                return "Claude API error: \(message)"
            case .decodingError: return "Claude sent an unexpected reply. Try again."
            case .networkError: return "Couldn't reach Claude. Check your connection and try again."
            case .rateLimited: return "Too many imports at once. Wait a minute and try again."
            case .invalidAPIKey: return "Your API key is invalid. Remove it and add a new key in Settings."
            case .notARecipe: return "This page doesn't appear to contain a recipe."
            case .imageTooLarge: return "The image is too large. Try a smaller photo or lower resolution."
            case .usageLimitReached:
                return "Your Anthropic account has reached its usage or credit limit. Check your plan in the Claude Console."
            case .refused: return "Claude declined to import this. Try a different page or photo."
            case .tooLong: return "This recipe is too long to import in one go. Try a page with just the recipe, or fewer photos."
            case .incomplete: return "Claude didn't finish reading the page. Try again."
            }
        }

        static func == (lhs: APIError, rhs: APIError) -> Bool {
            switch (lhs, rhs) {
            case (.noAPIKey, .noAPIKey): return true
            case (.invalidResponse(let a, _), .invalidResponse(let b, _)): return a == b
            case (.decodingError, .decodingError): return true
            case (.networkError, .networkError): return true
            case (.rateLimited, .rateLimited): return true
            case (.invalidAPIKey, .invalidAPIKey): return true
            case (.notARecipe, .notARecipe): return true
            case (.imageTooLarge, .imageTooLarge): return true
            case (.usageLimitReached, .usageLimitReached): return true
            case (.refused, .refused): return true
            case (.tooLong, .tooLong): return true
            case (.incomplete, .incomplete): return true
            default: return false
            }
        }
    }

    /// The model family imports use. Each import runs the family's newest
    /// version, found by `ClaudeModelResolver`.
    enum ClaudeModel: String, CaseIterable, Identifiable, Sendable {
        case haiku
        case sonnet
        case opus

        static let defaultModel: ClaudeModel = .sonnet

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .haiku: return "Haiku (fastest)"
            case .sonnet: return "Sonnet (balanced)"
            case .opus: return "Opus (most capable)"
            }
        }

        /// Every version of the family starts with this, e.g. "claude-opus-5-5".
        var idPrefix: String { "claude-\(rawValue)-" }

        /// The newest version when this build was made, used until the
        /// Models API says otherwise.
        var fallbackID: String {
            switch self {
            case .haiku: return "claude-haiku-5-5"
            case .sonnet: return "claude-sonnet-5-5"
            case .opus: return "claude-opus-5-5"
            }
        }

        /// The web fetch tool version. Sonnet and Opus support the version
        /// with dynamic filtering; Haiku keeps the basic one.
        var webFetchToolType: String {
            switch self {
            case .haiku: return "web_fetch_20250910"
            case .sonnet, .opus: return "web_fetch_20260209"
            }
        }

        /// Reads the stored setting. Earlier builds stored a model ID such as
        /// "claude-sonnet-4-6"; those map to their family.
        init(storedValue: String) {
            self = ClaudeModel(rawValue: storedValue)
                ?? ClaudeModel.allCases.first { storedValue.contains($0.rawValue) }
                ?? .defaultModel
        }
    }

    private static let apiURL = URL(string: "https://api.anthropic.com/v1/messages")!
    private static let modelsURL = URL(string: "https://api.anthropic.com/v1/models?limit=1000")!
    private static let apiVersion = "2023-06-01"
    /// Room for the model's thinking as well as the recipe. Current models
    /// think by default, and max_tokens caps both together.
    private static let maxTokens = 16000
    /// Thinking and fetching a page can take longer than URLSession's 60 seconds.
    private static let requestTimeout: TimeInterval = 300

    /// Send a URL to Claude with web_fetch tool and get a recipe markdown string.
    func extractRecipe(
        from url: String,
        apiKey: String,
        model: ClaudeModel,
        modelID: String,
        tagPrompt: String = ""
    ) async throws(APIError) -> String {
        let prompt = Self.buildPrompt(url: url, tagPrompt: tagPrompt)
        let body: [String: Any] = [
            "model": modelID,
            "max_tokens": Self.maxTokens,
            "messages": [["role": "user", "content": prompt]],
            "tools": [
                [
                    "type": model.webFetchToolType,
                    "name": "web_fetch",
                    "max_uses": 1,
                    "max_content_tokens": 50000
                ] as [String: Any]
            ]
        ]

        return try await extractRecipeFromResponse(apiKey: apiKey, body: body)
    }

    /// Extract a recipe from one or more photos by sending the images to Claude.
    func extractRecipeFromImages(
        images: [(data: Data, mediaType: String)],
        apiKey: String,
        modelID: String,
        tagPrompt: String = ""
    ) async throws(APIError) -> String {
        let prompt = Self.buildPhotoPrompt(imageCount: images.count, tagPrompt: tagPrompt)

        var contentBlocks: [[String: Any]] = images.map { image in
            [
                "type": "image",
                "source": [
                    "type": "base64",
                    "media_type": image.mediaType,
                    "data": image.data.base64EncodedString()
                ] as [String: Any]
            ] as [String: Any]
        }
        contentBlocks.append([
            "type": "text",
            "text": prompt
        ])

        let body: [String: Any] = [
            "model": modelID,
            "max_tokens": Self.maxTokens,
            "messages": [
                ["role": "user", "content": contentBlocks] as [String: Any]
            ]
        ]

        return try await extractRecipeFromResponse(apiKey: apiKey, body: body)
    }

    /// Verify the API key with a minimal request.
    func verifyAPIKey(_ apiKey: String) async throws(APIError) -> Bool {
        let body: [String: Any] = [
            "model": ClaudeModel.haiku.fallbackID,
            "max_tokens": 1,
            // One token leaves no room to think.
            "thinking": ["type": "disabled"],
            "messages": [["role": "user", "content": "Hi"]]
        ]

        _ = try await sendRequest(apiKey: apiKey, body: body)
        return true
    }

    /// The IDs of the models the key can use, newest first. Listing models is free.
    func listModelIDs(apiKey: String) async throws(APIError) -> [String] {
        var request = URLRequest(url: Self.modelsURL)
        request.httpMethod = "GET"
        let data = try await send(request, apiKey: apiKey)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["data"] as? [[String: Any]] else {
            throw .decodingError
        }
        return models.compactMap { $0["id"] as? String }
    }

    /// Strip markdown image syntax `![...](...)` from text.
    static func stripImageSyntax(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"!\[.*?\]\(.*?\)"#,
            with: "",
            options: .regularExpression
        )
    }

    /// Shared recipe formatting instructions used by both website and photo prompts.
    static func recipeExtractionInstructions(tagPrompt: String) -> String {
        var instructions = """
        Format the recipe with these exact specifications:
        1. Title: Use H1 heading (single #)
        2. Description: A brief 1-2 sentence description of the dish on the next line
        3. Tags: Add a blank line, then italicized tags separated by commas (e.g., *asian, slow-cooker*)
        4. Servings: Add a blank line, then bold text showing servings and portion size (e.g., **6 Servings, 1.5 cups**)
        5. Separator: Add a horizontal rule (---)
        6. Ingredients List:
           * Each ingredient on its own line starting with a dash
           * Italicize quantities (e.g., *2 1/2 lb*, *1/2 c*, *1 T*)
           * Use slash fractions (1/2, 1/4, 3/4) instead of unicode fractions
           * Follow quantity with ingredient description
           * Maintain original measurements and abbreviations
           * Do not include a heading that says "Ingredients" for this section.
        7. Separator: Add another horizontal rule (---)
        8. Instructions:
           * Number each step
           * Use clear, sequential formatting
           * Maintain original wording and details
           * Do not include a heading that says "Instructions" for this section.
        9. Attribution: If source information is provided, add it at the end in the format: "*Attribution:* [Author Name], [URL]"
        Preserve all recipe details including ingredient amounts, cooking times, temperatures, and special notes. Format any garnishes, serving suggestions, or optional ingredients as separate ingredient lines.

        Important rules:
        - Do NOT include any images, image links, or markdown image syntax (![...](...)). The output must be plain text and markdown only.
        - If the content does not contain a recipe, respond with exactly: NOT_A_RECIPE
        - Do not attempt to fabricate a recipe from non-recipe content.
        - Do NOT wrap your response in code fences. Output the raw markdown directly.

        Output ONLY the recipe markdown, with no preamble or commentary.
        """

        if !tagPrompt.isEmpty {
            instructions += "\n\n" + tagPrompt
        }

        return instructions
    }

    /// Build the extraction prompt with URL interpolated.
    static func buildPrompt(url: String, tagPrompt: String = "") -> String {
        """
        Fetch the following URL and extract the recipe into structured markdown format:

        \(url)

        \(recipeExtractionInstructions(tagPrompt: tagPrompt))
        """
    }

    /// Build the extraction prompt for one or more photos.
    static func buildPhotoPrompt(imageCount: Int = 1, tagPrompt: String = "") -> String {
        let preamble = if imageCount > 1 {
            "These photos show different parts of the same recipe (e.g., a multi-page cookbook spread). Combine them into a single complete recipe in structured markdown format."
        } else {
            "Extract the recipe from this photo into structured markdown format."
        }

        return """
        \(preamble)

        \(recipeExtractionInstructions(tagPrompt: tagPrompt))
        """
    }

    // MARK: - Private

    /// How many times a paused turn is continued before giving up. Server tools
    /// such as web fetch can pause a long turn (`stop_reason` "pause_turn").
    static let maxContinuations = 2

    /// Shared response parsing for both website and photo extraction.
    private func extractRecipeFromResponse(apiKey: String, body: [String: Any]) async throws(APIError) -> String {
        var body = body
        for _ in 0...Self.maxContinuations {
            let data = try await sendRequest(apiKey: apiKey, body: body)
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw .decodingError
            }
            if let text = try Self.recipeText(fromReply: json) {
                return Self.stripImageSyntax(text)
            }
            // Paused: send the reply back so Claude carries on where it stopped.
            var messages = body["messages"] as? [[String: Any]] ?? []
            guard let content = json["content"] as? [[String: Any]] else { throw .decodingError }
            messages.append(["role": "assistant", "content": content])
            body["messages"] = messages
        }
        throw .incomplete
    }

    /// The recipe text in a reply, or nil if Claude paused and should be continued.
    nonisolated static func recipeText(fromReply json: [String: Any]) throws(APIError) -> String? {
        switch json["stop_reason"] as? String {
        case "refusal":
            // A safety classifier or the model declined: HTTP 200 with no usable content.
            throw .refused
        case "max_tokens":
            // Cut off mid-recipe. Saving it would quietly drop the end.
            throw .tooLong
        case "pause_turn":
            return nil
        default:
            break
        }
        guard let content = json["content"] as? [[String: Any]] else {
            throw .decodingError
        }

        // Find the last text block — for website imports this is Claude's analysis
        // after fetching the page; for photo imports it's the direct response.
        guard let text = content.last(where: { $0["type"] as? String == "text" })?["text"] as? String else {
            throw .decodingError
        }

        if text.trimmingCharacters(in: .whitespacesAndNewlines) == "NOT_A_RECIPE" {
            throw .notARecipe
        }
        return text
    }

    /// Send a request to the Anthropic Messages API and handle common error responses.
    private func sendRequest(apiKey: String, body: [String: Any]) async throws(APIError) -> Data {
        var request = URLRequest(url: Self.apiURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = Self.requestTimeout
        return try await send(request, apiKey: apiKey)
    }

    /// Sends a request with the API headers and maps error responses.
    private func send(_ request: URLRequest, apiKey: String) async throws(APIError) -> Data {
        var request = request
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw .networkError(underlying: error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            // Parse the API error message from the response body
            let apiMessage = Self.parseErrorMessage(from: data)
            throw Self.mapError(statusCode: http.statusCode, message: apiMessage)
        }

        return data
    }

    /// Map a non-2xx response to an APIError.
    ///
    /// A workspace over its spend limit returns HTTP 400 with "You have reached your
    /// specified workspace API usage limits…" (confirmed 2026-11-30). "credit balance"
    /// covers an account out of prepaid credit (not yet confirmed against the API).
    nonisolated static func mapError(statusCode: Int, message: String) -> APIError {
        switch statusCode {
        case 401:
            return .invalidAPIKey
        case 429:
            return .rateLimited
        case 400 where isUsageLimitMessage(message):
            return .usageLimitReached(message: message)
        case 402:
            // billing_error: the account can't be charged (for example, out of credit).
            return .usageLimitReached(message: message)
        default:
            return .invalidResponse(statusCode: statusCode, message: message)
        }
    }

    private nonisolated static func isUsageLimitMessage(_ message: String) -> Bool {
        let lowered = message.lowercased()
        return lowered.contains("usage limits") || lowered.contains("credit balance")
    }

    /// Parse the error message from an Anthropic API error response.
    /// Format: {"type": "error", "error": {"type": "...", "message": "..."}}
    private static func parseErrorMessage(from data: Data) -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = json["error"] as? [String: Any],
              let message = error["message"] as? String else {
            return String(data: data, encoding: .utf8) ?? ""
        }
        return message
    }
}
