//
//  KeyVerifier.swift
//  OpenCookbook
//
//  Seam for checking an API key, so view models can be tested without the network
//

import Foundation

/// Checks that an API key works. Throws the API error when it doesn't.
typealias KeyVerifier = @MainActor @Sendable (String) async throws(AnthropicAPIService.APIError) -> Void

enum KeyVerifiers {
    /// Verifies against the Anthropic API with the existing one-token Haiku request.
    static let anthropic: KeyVerifier = { key throws(AnthropicAPIService.APIError) in
        _ = try await AnthropicAPIService().verifyAPIKey(key)
    }
}
