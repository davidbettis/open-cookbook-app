//
//  RecipeFileMonitorListingTests.swift
//  OpenCookbookTests
//
//  Which files in a folder listing count as recipes
//

import Foundation
import Testing
@testable import OpenCookbook

@Suite("Recipe folder listing")
struct RecipeFileMonitorListingTests {
    private let folder = URL(fileURLWithPath: "/recipes", isDirectory: true)

    private func names(_ files: [String]) -> [String] {
        RecipeFileMonitor.recipeURLs(in: files.map { folder.appendingPathComponent($0) })
            .map(\.lastPathComponent)
    }

    @Test("Lists .md files, sorted, and skips other and hidden files")
    func listsMarkdown() {
        #expect(names(["Soup.md", "notes.txt", ".DS_Store", "Bread.MD", ".hidden.md"]) == ["Bread.MD", "Soup.md"])
    }

    @Test("An iCloud placeholder is listed under the recipe's real name")
    func placeholderUsesRealName() {
        let urls = RecipeFileMonitor.recipeURLs(in: [folder.appendingPathComponent(".Chili.md.icloud")])
        #expect(urls == [folder.appendingPathComponent("Chili.md")])
    }

    @Test("Placeholders for other file types are skipped")
    func otherPlaceholdersSkipped() {
        #expect(names([".photo.jpg.icloud", ".notes.txt.icloud"]).isEmpty)
    }

    @Test("A recipe and its placeholder are listed once")
    func noDuplicates() {
        #expect(names(["Chili.md", ".Chili.md.icloud"]) == ["Chili.md"])
    }
}
