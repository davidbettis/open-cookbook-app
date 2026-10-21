//
//  RecipeStoreTests.swift
//  OpenCookbookTests
//
//  Unit tests for RecipeStore
//

import Testing
import Foundation
import RecipeMD
@testable import OpenCookbook

@Suite("RecipeStore Tests", .serialized)
@MainActor
struct RecipeStoreTests {

    // MARK: - Helper Methods

    /// Create a temporary test directory with recipe files
    func createTestDirectory(with recipes: [String: String]) -> URL {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RecipeStoreTests_\(UUID().uuidString)")

        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        for (filename, content) in recipes {
            let fileURL = tempDir.appendingPathComponent(filename)
            try? content.write(to: fileURL, atomically: true, encoding: .utf8)
        }

        return tempDir
    }

    /// Clean up test directory
    func cleanupTestDirectory(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Loading Tests

    @Test("Load recipes from folder")
    func loadRecipesFromFolder() async throws {
        let recipes = [
            "cookies.md": """
            # Chocolate Chip Cookies

            Delicious cookies.

            *dessert, baking*

            **24 cookies**

            ---

            - flour
            - sugar

            ---

            Bake.
            """,
            "pasta.md": """
            # Pasta Carbonara

            Classic Italian dish.

            *dinner, italian*

            ---

            - pasta
            - eggs

            ---

            Cook.
            """
        ]

        let testDir = createTestDirectory(with: recipes)
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(testDir)
        }

        await store.loadRecipes(from: testDir)

        // Verify recipes were loaded
        #expect(store.recipes.count == 2)
        #expect(store.parseErrors.isEmpty)

        // Verify recipes are sorted by title
        #expect(store.recipes[0].title == "Chocolate Chip Cookies")
        #expect(store.recipes[1].title == "Pasta Carbonara")

        // Verify metadata was parsed correctly
        let cookies = store.recipes[0]
        #expect(cookies.tags == ["dessert", "baking"])
        #expect(cookies.description == "Delicious cookies.")
    }

    @Test("Handle empty folder")
    func handleEmptyFolder() async throws {
        let testDir = createTestDirectory(with: [:])
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(testDir)
        }

        await store.loadRecipes(from: testDir)

        #expect(store.recipes.isEmpty)
        #expect(store.parseErrors.isEmpty)
    }

    @Test("Handle invalid recipe files")
    func handleInvalidRecipeFiles() async throws {
        let recipes = [
            "valid.md": """
            # Valid Recipe

            This is valid.

            ---

            - ingredient

            ---
            """,
            "invalid.md": """
            This file has no title!

            Just some content.
            """
        ]

        let testDir = createTestDirectory(with: recipes)
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(testDir)
        }

        await store.loadRecipes(from: testDir)

        // Verify valid recipe was loaded
        #expect(store.recipes.count == 1)
        #expect(store.recipes[0].title == "Valid Recipe")

        // Verify invalid recipe is in errors
        #expect(store.parseErrors.count == 1)
    }

    // MARK: - Refresh Tests

    @Test("Refresh recipes updates list")
    func refreshRecipesUpdatesList() async throws {
        let recipes = [
            "recipe1.md": """
            # Recipe One

            First recipe.

            ---

            - ingredient

            ---
            """
        ]

        let testDir = createTestDirectory(with: recipes)
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(testDir)
        }

        await store.loadRecipes(from: testDir)

        #expect(store.recipes.count == 1)

        // Add another recipe
        let newRecipe = """
        # Recipe Two

        Second recipe.

        ---

        - ingredient

        ---
        """
        let newFileURL = testDir.appendingPathComponent("recipe2.md")
        try newRecipe.write(to: newFileURL, atomically: true, encoding: .utf8)

        // Refresh
        await store.refreshRecipes()

        // Verify both recipes are now loaded
        #expect(store.recipes.count == 2)
    }

    // MARK: - Caching Tests

    @Test("Caching prevents re-parsing unchanged files")
    func cachingPreventsReparsing() async throws {
        let recipes = [
            "recipe.md": """
            # Test Recipe

            A test recipe for caching.

            ---

            - ingredient

            ---
            """
        ]

        let testDir = createTestDirectory(with: recipes)
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(testDir)
        }

        // First load
        await store.loadRecipes(from: testDir)
        let firstLoad = store.recipes[0]

        // Second load without changes
        await store.refreshRecipes()
        let secondLoad = store.recipes[0]

        // Verify same recipe instance (from cache)
        #expect(firstLoad.id == secondLoad.id)
        #expect(firstLoad.fileModifiedDate == secondLoad.fileModifiedDate)
    }

    @Test("Cache invalidates when file modified")
    func cacheInvalidatesWhenModified() async throws {
        let recipes = [
            "recipe.md": """
            # Original Title

            Original content.

            ---

            - ingredient

            ---
            """
        ]

        let testDir = createTestDirectory(with: recipes)
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(testDir)
        }

        // First load
        await store.loadRecipes(from: testDir)
        #expect(store.recipes[0].title == "Original Title")

        // Wait a bit to ensure modification date changes
        try await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds

        // Modify the file
        let modifiedContent = """
        # Modified Title

        Modified content.

        ---

        - ingredient

        ---
        """
        let fileURL = testDir.appendingPathComponent("recipe.md")
        try modifiedContent.write(to: fileURL, atomically: true, encoding: .utf8)

        // Refresh
        await store.refreshRecipes()

        // Verify new content was parsed
        #expect(store.recipes[0].title == "Modified Title")
        #expect(store.recipes[0].description == "Modified content.")
    }

    // MARK: - Reset Tests

    @Test("Reset clears all data")
    func resetClearsAllData() async throws {
        let recipes = [
            "recipe.md": """
            # Test Recipe

            Content.

            ---

            - ingredient

            ---
            """
        ]

        let testDir = createTestDirectory(with: recipes)
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(testDir)
        }

        await store.loadRecipes(from: testDir)

        #expect(!store.recipes.isEmpty)

        // Reset
        store.reset()

        // Verify everything is cleared
        #expect(store.recipes.isEmpty)
        #expect(store.parseErrors.isEmpty)
    }

    // MARK: - Loading State Tests

    @Test("Loading state updates correctly")
    func loadingStateUpdates() async throws {
        let recipes = [
            "recipe.md": """
            # Test Recipe

            Content.

            ---

            - ingredient

            ---
            """
        ]

        let testDir = createTestDirectory(with: recipes)
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(testDir)
        }

        #expect(store.isLoading == false)

        // Load recipes
        await store.loadRecipes(from: testDir)

        #expect(store.isLoading == false)
        #expect(!store.recipes.isEmpty)
    }

    // MARK: - ID Stability Tests

    private static let stableIDRecipe = """
    # Probe Cookies

    Cookies.

    *dessert*

    ---

    - *1 cup* flour

    ---

    Bake.
    """

    @Test("Recipe ID survives the refresh that follows a bulk tag edit")
    func idStableAfterBulkTagRefresh() async throws {
        let testDir = createTestDirectory(with: ["cookies.md": Self.stableIDRecipe])
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(testDir)
        }

        await store.loadRecipes(from: testDir)
        let originalID = try #require(store.recipes.first?.id)

        _ = store.bulkAddTags(["quick"], to: [originalID])
        // The file monitor triggers this after our own write
        await store.refreshRecipes()

        #expect(store.recipes.first?.id == originalID)
        #expect(store.recipes.first?.tags.contains("quick") == true)
    }

    @Test("Recipe ID survives the refresh that follows updateRecipe")
    func idStableAfterUpdateRefresh() async throws {
        let testDir = createTestDirectory(with: ["cookies.md": Self.stableIDRecipe])
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(testDir)
        }

        await store.loadRecipes(from: testDir)
        var recipeFile = try #require(store.recipes.first)
        let originalID = recipeFile.id

        recipeFile.recipe.description = "Changed"
        try await store.updateRecipe(recipeFile)
        await store.refreshRecipes()

        #expect(store.recipes.first?.id == originalID)
        #expect(store.recipes.first?.description == "Changed")
    }

    @Test("Recipe ID survives an external edit to its file")
    func idStableAfterExternalEdit() async throws {
        let testDir = createTestDirectory(with: ["cookies.md": Self.stableIDRecipe])
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(testDir)
        }

        await store.loadRecipes(from: testDir)
        let originalID = try #require(store.recipes.first?.id)

        let fileURL = testDir.appendingPathComponent("cookies.md")
        let edited = Self.stableIDRecipe.replacingOccurrences(of: "Cookies.", with: "Edited elsewhere.")
        try edited.write(to: fileURL, atomically: true, encoding: .utf8)
        // Make sure the modification date differs from the cached one
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(10)], ofItemAtPath: fileURL.path)
        await store.refreshRecipes()

        #expect(store.recipes.first?.id == originalID)
        #expect(store.recipes.first?.description == "Edited elsewhere.")
    }

    // MARK: - Folder Switching Tests

    @Test("Loading a new folder after reset shows only the new folder's recipes")
    func loadAfterResetSwitchesFolder() async throws {
        let firstDir = createTestDirectory(with: ["cookies.md": Self.stableIDRecipe])
        let secondDir = createTestDirectory(with: [
            "pasta.md": Self.stableIDRecipe.replacingOccurrences(of: "Probe Cookies", with: "Pasta")
        ])
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(firstDir)
            cleanupTestDirectory(secondDir)
        }

        await store.loadRecipes(from: firstDir)
        store.reset()
        await store.loadRecipes(from: secondDir)

        #expect(store.recipes.map(\.title) == ["Pasta"])
    }

    @Test("reset() during a load lets the next folder load instead of being skipped")
    func resetDuringLoadDoesNotBlockNextLoad() async throws {
        let firstDir = createTestDirectory(with: [
            "a.md": Self.stableIDRecipe,
            "b.md": Self.stableIDRecipe,
            "c.md": Self.stableIDRecipe
        ])
        let secondDir = createTestDirectory(with: [
            "pasta.md": Self.stableIDRecipe.replacingOccurrences(of: "Probe Cookies", with: "Pasta")
        ])
        let store = RecipeStore()
        defer {
            store.reset()
            cleanupTestDirectory(firstDir)
            cleanupTestDirectory(secondDir)
        }

        let firstLoad = Task { await store.loadRecipes(from: firstDir) }
        // Let the first load start and suspend inside its pass
        await Task.yield()
        store.reset()
        await store.loadRecipes(from: secondDir)
        await firstLoad.value

        #expect(store.recipes.map(\.title) == ["Pasta"])
        #expect(store.isLoading == false)
    }
}
