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
        #expect(SharedKeyMessages.importFailure(.invalidAPIKey, status: .notShared) == nil)
        #expect(SharedKeyMessages.importFailure(Self.limit, status: .notShared) == nil)
    }

    @Test("Import failures unrelated to the key use the default text")
    func importUnrelatedError() {
        #expect(SharedKeyMessages.importFailure(.rateLimited, status: .shared(from: "David")) == nil)
        #expect(SharedKeyMessages.importFailure(.notARecipe, status: .shared(from: "David")) == nil)
    }

    @Test("Revoked shared key names the sharer")
    func importRevoked() {
        #expect(SharedKeyMessages.importFailure(.invalidAPIKey, status: .shared(from: "David"))
            == "The key shared by David no longer works. Ask them for a new code.")
        #expect(SharedKeyMessages.importFailure(.invalidAPIKey, status: .shared(from: nil))
            == "The shared key no longer works. Ask the person who shared it for a new code.")
    }

    @Test("Shared key over its limit names the sharer")
    func importLimit() {
        #expect(SharedKeyMessages.importFailure(Self.limit, status: .shared(from: "David"))
            == "David's shared key has reached its spending limit for now. Ask them to raise it, or try again later.")
        #expect(SharedKeyMessages.importFailure(Self.limit, status: .shared(from: nil))
            == "The shared key has reached its spending limit for now. Ask the person who shared it to raise it, or try again later.")
    }

    // MARK: - Import failure text (import and Settings verify)

    @Test("Shared invalid key shows the sharer message")
    func importTextSharedInvalid() {
        #expect(SharedKeyMessages.importFailureText(.invalidAPIKey, status: .shared(from: "David"))
            == "The key shared by David no longer works. Ask them for a new code.")
    }

    @Test("Shared key over its limit shows the sharer limit message")
    func importTextSharedLimit() {
        #expect(SharedKeyMessages.importFailureText(Self.limit, status: .shared(from: "David"))
            == "David's shared key has reached its spending limit for now. Ask them to raise it, or try again later.")
    }

    @Test("A key that isn't shared keeps the existing messages")
    func importTextNotShared() {
        #expect(SharedKeyMessages.importFailureText(.invalidAPIKey, status: .notShared)
            == APIError.invalidAPIKey.errorDescription)
        #expect(SharedKeyMessages.importFailureText(Self.limit, status: .notShared)
            == Self.limit.errorDescription)
        #expect(SharedKeyMessages.importFailureText(.rateLimited, status: .shared(from: "David"))
            == APIError.rateLimited.errorDescription)
    }

    // MARK: - Confirm failures

    @Test("Confirm failures name the sharer")
    func confirmFailures() {
        #expect(SharedKeyMessages.confirmFailure(.invalidAPIKey, from: "David")
            == "This key isn't valid anymore. Ask David for a new code.")
        #expect(SharedKeyMessages.confirmFailure(.invalidAPIKey, from: nil)
            == "This key isn't valid anymore. Ask the person who shared it for a new code.")
        #expect(SharedKeyMessages.confirmFailure(Self.limit, from: "David")
            == "This key has reached its spending limit. Ask David to raise it.")
        #expect(SharedKeyMessages.confirmFailure(Self.limit, from: nil)
            == "This key has reached its spending limit. Ask the person who shared it to raise it.")
        #expect(SharedKeyMessages.confirmFailure(.networkError(underlying: "offline"), from: "David")
            == SharedKeyMessages.networkFailure)
        #expect(SharedKeyMessages.confirmFailure(.rateLimited, from: "David")
            == APIError.rateLimited.errorDescription)
    }

    // MARK: - Owner failures

    @Test("Owner verify failures explain what to fix")
    func ownerFailures() {
        #expect(SharedKeyMessages.ownerVerifyFailure(.invalidAPIKey)
            == "Claude rejected this key. Make sure you copied the whole key from the Console.")
        #expect(SharedKeyMessages.ownerVerifyFailure(Self.limit)
            == "This key's workspace has already hit its spend limit. Raise it before sharing.")
        #expect(SharedKeyMessages.ownerVerifyFailure(.networkError(underlying: "offline"))
            == SharedKeyMessages.networkFailure)
        #expect(SharedKeyMessages.ownerVerifyFailure(.rateLimited)
            == APIError.rateLimited.errorDescription)
    }
}
