//
//  SharedKeyMessagesTests.swift
//  OpenCookbookTests
//
//  Tests for SharedKeyMessages
//

import Foundation
import Testing
@testable import OpenCookbook

@Suite("SharedKeyMessages Tests")
struct SharedKeyMessagesTests {
    typealias APIError = AnthropicAPIService.APIError

    static let limit = APIError.usageLimitReached(message: "You have reached your specified workspace API usage limits.")

    // MARK: - Import failures

    @Test("Import failures for a key that isn't shared use the default text")
    func importNotShared() {
        #expect(SharedKeyMessages.importFailure(.invalidAPIKey, source: .own) == nil)
        #expect(SharedKeyMessages.importFailure(Self.limit, source: .own) == nil)
    }

    @Test("Import failures unrelated to the key use the default text")
    func importUnrelatedError() {
        #expect(SharedKeyMessages.importFailure(.rateLimited, source: .shared(from: "David")) == nil)
        #expect(SharedKeyMessages.importFailure(.notARecipe, source: .shared(from: "David")) == nil)
    }

    @Test("Revoked shared key names the sharer")
    func importRevoked() {
        #expect(SharedKeyMessages.importFailure(.invalidAPIKey, source: .shared(from: "David"))
            == "The key shared by David no longer works. Ask them to send a new one.")
        #expect(SharedKeyMessages.importFailure(.invalidAPIKey, source: .shared(from: nil))
            == "The shared key no longer works. Ask the person who shared it to send a new one.")
    }

    @Test("Shared key over its limit names the sharer")
    func importLimit() {
        #expect(SharedKeyMessages.importFailure(Self.limit, source: .shared(from: "David"))
            == "David's shared key has reached its spending limit for now. Ask them to raise it, or try again later.")
        #expect(SharedKeyMessages.importFailure(Self.limit, source: .shared(from: nil))
            == "The shared key has reached its spending limit for now. Ask the person who shared it to raise it, or try again later.")
    }

    // MARK: - Import failure text (import and Settings verify)

    @Test("Shared invalid key shows the sharer message")
    func importTextSharedInvalid() {
        #expect(SharedKeyMessages.importFailureText(.invalidAPIKey, source: .shared(from: "David"))
            == "The key shared by David no longer works. Ask them to send a new one.")
    }

    @Test("Shared key over its limit shows the sharer limit message")
    func importTextSharedLimit() {
        #expect(SharedKeyMessages.importFailureText(Self.limit, source: .shared(from: "David"))
            == "David's shared key has reached its spending limit for now. Ask them to raise it, or try again later.")
    }

    @Test("A key that isn't shared keeps the existing messages")
    func importTextNotShared() {
        #expect(SharedKeyMessages.importFailureText(.invalidAPIKey, source: .own)
            == APIError.invalidAPIKey.errorDescription)
        #expect(SharedKeyMessages.importFailureText(Self.limit, source: .own)
            == Self.limit.errorDescription)
        #expect(SharedKeyMessages.importFailureText(.rateLimited, source: .shared(from: "David"))
            == APIError.rateLimited.errorDescription)
    }
}
