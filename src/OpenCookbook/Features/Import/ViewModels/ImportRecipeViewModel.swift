//
//  ImportRecipeViewModel.swift
//  OpenCookbook
//
//  Orchestrates the import flow: validate input -> call Claude API -> parse result
//

import Foundation
import os.log
import RecipeMD
import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

private let logger = Logger(subsystem: "com.opencookbook", category: "Import")

@MainActor
@Observable
class ImportRecipeViewModel {
    enum ImportSource: String, CaseIterable, Identifiable {
        case website
        case photo

        var id: String { rawValue }
    }

    enum ImportState: Equatable {
        case idle
        case extractingRecipe
        case success(String)
        case error(String)
    }

    var source: ImportSource = .website
    var urlText: String = ""
    var selectedImages: [(data: Data, mediaType: String)] = []
    var state: ImportState = .idle
    var tagPrompt: String = ""

    static let maxPhotos = 5

    var canAddMorePhotos: Bool {
        selectedImages.count < Self.maxPhotos
    }

    @ObservationIgnored
    @AppStorage("claudeModel") private var claudeModelRawValue: String = AnthropicAPIService.ClaudeModel.defaultModel.rawValue

    @ObservationIgnored
    private let keyStore: any ImportKeyStoring

    @ObservationIgnored
    private let modelResolver: ClaudeModelResolver

    init(keyStore: any ImportKeyStoring = ImportKeyStore(), modelResolver: ClaudeModelResolver = ClaudeModelResolver()) {
        self.keyStore = keyStore
        self.modelResolver = modelResolver
    }

    var isImporting: Bool {
        if case .extractingRecipe = state { return true }
        return false
    }

    var statusMessage: String {
        switch state {
        case .extractingRecipe:
            if source == .website {
                return "Importing recipe…"
            }
            return selectedImages.count > 1
                ? "Importing from \(selectedImages.count) photos…"
                : "Importing from photo…"
        default: return ""
        }
    }

    /// A key is selected for imports.
    var hasAPIKey: Bool {
        keyStore.selectedEntry() != nil
    }

    /// Why import can't run, for the setup prompt and the error state.
    var missingKeyMessage: String {
        keyStore.entries().isEmpty ? Self.noKeyMessage : Self.noSelectedKeyMessage
    }

    static let noKeyMessage = "Add a Claude key in Settings to import recipes."
    static let noSelectedKeyMessage = "No key is selected for imports. Choose a key in Settings."
    static let keyUnreadableMessage = "Couldn't read your key. Try again, or remove it and add it again in Settings."

    #if canImport(UIKit)
    func addImage(_ image: UIImage) {
        guard canAddMorePhotos else { return }
        if let data = Self.preparedForUpload(image) {
            selectedImages.append((data: data, mediaType: "image/jpeg"))
        }
    }
    #endif

    func removeImage(at index: Int) {
        guard selectedImages.indices.contains(index) else { return }
        selectedImages.remove(at: index)
    }

    func importRecipe() async {
        switch source {
        case .website:
            await importFromWebsite()
        case .photo:
            await importFromPhoto()
        }
    }

    // MARK: - Website Import

    private func importFromWebsite() async {
        guard let url = URL(string: urlText),
              let scheme = url.scheme,
              scheme == "http" || scheme == "https" else {
            state = .error("Please enter a valid URL.")
            return
        }

        await callAPI(failureContext: "this page", fallbackHint: "Try a different URL.") { service, apiKey, model, modelID in
            logger.debug("Importing recipe from \(self.urlText) using model \(modelID)")
            return try await service.extractRecipe(
                from: urlText,
                apiKey: apiKey,
                model: model,
                modelID: modelID,
                tagPrompt: tagPrompt
            )
        }
    }

    // MARK: - Photo Import

    private func importFromPhoto() async {
        guard !selectedImages.isEmpty else {
            state = .error("No photo selected.")
            return
        }

        await callAPI(failureContext: "this photo", fallbackHint: "Try a different photo.") { service, apiKey, _, modelID in
            let totalBytes = selectedImages.reduce(0) { $0 + $1.data.count }
            logger.debug("Importing recipe from \(self.selectedImages.count) photo(s) (\(totalBytes) bytes) using model \(modelID)")
            return try await service.extractRecipeFromImages(
                images: selectedImages,
                apiKey: apiKey,
                modelID: modelID,
                tagPrompt: tagPrompt
            )
        }
    }

    // MARK: - Shared Import Logic

    /// Shared implementation for calling the API, cleaning the response, and validating the result.
    private func callAPI(
        failureContext: String,
        fallbackHint: String,
        extract: (AnthropicAPIService, String, AnthropicAPIService.ClaudeModel, String) async throws -> String
    ) async {
        do {
            guard let apiKey = try keyStore.readSelectedKey(), !apiKey.isEmpty else {
                state = .error(missingKeyMessage)
                return
            }
            let model = AnthropicAPIService.ClaudeModel(storedValue: claudeModelRawValue)

            state = .extractingRecipe

            let modelID = await modelResolver.modelID(for: model, apiKey: apiKey)
            let service = AnthropicAPIService()
            let rawMarkdown = try await extract(service, apiKey, model, modelID)

            #if DEBUG
            logger.debug("Raw Claude response (\(rawMarkdown.count) chars):\n\(rawMarkdown)")
            #endif

            let markdown = Self.cleanMarkdown(rawMarkdown)

            #if DEBUG
            logger.debug("Cleaned markdown (\(markdown.count) chars):\n\(markdown)")
            #endif

            let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("# ") else {
                logger.error("Response does not start with '# ' — not a valid recipe heading")
                state = .error("Could not extract a recipe from \(failureContext). \(fallbackHint)")
                return
            }

            state = .success(markdown)
        } catch let error as AnthropicAPIService.APIError {
            logger.error("API error: \(error.errorDescription ?? "unknown")")
            state = .error(SharedKeyMessages.importFailureText(error, source: keyStore.selectedEntry()?.source))
        } catch let error as KeychainService.KeychainError {
            logger.error("Couldn't read the import key: \(error.errorDescription ?? "unknown")")
            state = .error(Self.keyUnreadableMessage)
        } catch {
            logger.error("Import failed: \(error.localizedDescription)")
            state = .error("Could not extract a recipe from \(failureContext). \(fallbackHint)")
        }
    }

    // MARK: - Image Resizing

    #if canImport(UIKit)
    /// Longest side sent to Claude, in pixels. Claude scales larger images down to
    /// about this size anyway, so bigger photos only cost upload time, and photos
    /// over 8000 px are rejected outright.
    static let maxUploadDimension: CGFloat = 1568

    /// The photo as JPEG, scaled so its longest side is at most `maxUploadDimension`.
    /// One scale and one encode, which keeps the main thread responsive.
    static func preparedForUpload(_ image: UIImage) -> Data? {
        let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let longest = max(pixelSize.width, pixelSize.height)
        guard longest > 0 else { return nil }
        let factor = min(1, maxUploadDimension / longest)
        let newSize = CGSize(width: (pixelSize.width * factor).rounded(), height: (pixelSize.height * factor).rounded())

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
    #endif

    // MARK: - Markdown Cleaning

    /// Extract the recipe markdown from Claude's response.
    /// Handles: code fences (embedded or wrapping), preamble text, trailing caveats.
    static func cleanMarkdown(_ text: String) -> String {
        // Strategy 1: Extract content from code fences (```markdown ... ``` or ``` ... ```)
        // The fences may be embedded within surrounding prose.
        if let fenced = extractFromCodeFence(text) {
            return fenced.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Strategy 2: Find the first # heading and take everything from there
        if let headingRange = text.range(of: "\n# ", options: []) {
            let fromHeading = String(text[text.index(after: headingRange.lowerBound)...])
            return fromHeading.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Strategy 3: Response starts with # heading directly
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("# ") {
            return trimmed
        }

        // Give up — return as-is
        return trimmed
    }

    /// Extract content between the first pair of code fences in the text.
    private static func extractFromCodeFence(_ text: String) -> String? {
        // Find opening fence: ``` optionally followed by "markdown" or "md" then newline
        guard let openRange = text.range(of: "```") else { return nil }

        // Find the end of the opening fence line
        let afterOpen = text[openRange.upperBound...]
        guard let firstNewline = afterOpen.firstIndex(of: "\n") else { return nil }
        let contentStart = text.index(after: firstNewline)

        // Find closing fence after the content start
        let remaining = text[contentStart...]
        guard let closeRange = remaining.range(of: "\n```", options: []) else {
            // Try closing fence at end of string
            if remaining.hasSuffix("```") {
                let contentEnd = remaining.index(remaining.endIndex, offsetBy: -3)
                return String(remaining[..<contentEnd])
            }
            return nil
        }

        return String(remaining[..<closeRange.lowerBound])
    }
}
