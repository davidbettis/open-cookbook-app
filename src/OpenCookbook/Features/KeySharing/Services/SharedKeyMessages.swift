//
//  SharedKeyMessages.swift
//  OpenCookbook
//
//  User-facing text for API failures involving a shared key
//

import Foundation

/// Error text that names the person who shared a key, so the recipient knows who
/// to ask. Names come from `SharedKeyPayload.sanitizeFrom`, so they are already
/// cleaned and length-limited.
enum SharedKeyMessages {
    typealias APIError = AnthropicAPIService.APIError

    static let networkFailure = "Couldn't reach Claude to check the key. Check your connection and try again."

    /// Text for an import failure with the selected key.
    /// Returns nil when the key isn't shared or the error isn't about the key,
    /// meaning the caller should use `error.errorDescription`.
    static func importFailure(_ error: APIError, source: ImportKeyEntry.Source?) -> String? {
        guard case .shared(let from) = source else { return nil }

        switch error {
        case .invalidAPIKey:
            if let from {
                return "The key shared by \(from) no longer works. Ask them for a new code."
            }
            return "The shared key no longer works. Ask the person who shared it for a new code."
        case .usageLimitReached:
            if let from {
                return "\(from)'s shared key has reached its spending limit for now. Ask them to raise it, or try again later."
            }
            return "The shared key has reached its spending limit for now. Ask the person who shared it to raise it, or try again later."
        default:
            return nil
        }
    }

    /// The full text to show for an import failure: the sharer-aware message
    /// when one applies, otherwise the error's own text.
    static func importFailureText(_ error: APIError, source: ImportKeyEntry.Source?) -> String {
        importFailure(error, source: source) ?? error.errorDescription ?? "An unknown error occurred."
    }

    /// Text for a failed check when a recipient confirms a shared key.
    static func confirmFailure(_ error: APIError, from: String?) -> String {
        let sharer = from ?? "the person who shared it"
        switch error {
        case .invalidAPIKey:
            return "This key isn't valid anymore. Ask \(sharer) for a new code."
        case .usageLimitReached:
            return "This key has reached its spending limit. Ask \(sharer) to raise it."
        case .networkError:
            return networkFailure
        default:
            return error.errorDescription ?? "Couldn't check this key. Try again."
        }
    }

    /// Text for a failed check when the person adds a key of their own.
    static func addOwnKeyFailure(_ error: APIError) -> String {
        switch error {
        case .invalidAPIKey:
            return "Claude rejected this key. Make sure you copied the whole key from the Console."
        case .usageLimitReached:
            return "This key has reached its spending limit. Raise it in the Claude Console, or use another key."
        case .networkError:
            return networkFailure
        default:
            return error.errorDescription ?? "Couldn't check this key. Try again."
        }
    }

    /// Text for a failed check when an owner creates a share code.
    static func ownerVerifyFailure(_ error: APIError) -> String {
        switch error {
        case .invalidAPIKey:
            return "Claude rejected this key. Make sure you copied the whole key from the Console."
        case .usageLimitReached:
            return "This key's workspace has already hit its spend limit. Raise it before sharing."
        case .networkError:
            return networkFailure
        default:
            return error.errorDescription ?? "Couldn't check this key. Try again."
        }
    }
}
