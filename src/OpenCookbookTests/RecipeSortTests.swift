//
//  RecipeSortTests.swift
//  OpenCookbookTests
//

import Foundation
import Testing
import RecipeMD
@testable import OpenCookbook

@MainActor
struct RecipeSortTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func recipe(_ title: String, edited: Date? = nil) -> RecipeFile {
        RecipeFile(
            filePath: URL(fileURLWithPath: "/tmp/\(title.lowercased()).md"),
            recipe: Recipe(title: title),
            fileModifiedDate: edited
        )
    }

    let apple = recipe("Apple pie", edited: now.addingTimeInterval(-300))
    let bread = recipe("Bread", edited: now.addingTimeInterval(-100))
    let curry = recipe("Curry", edited: nil)
    let dal = recipe("Dal", edited: now.addingTimeInterval(-200))

    var all: [RecipeFile] { [dal, curry, bread, apple] }

    @Test("Name sorts A to Z, ignoring case")
    func byName() {
        let sorted = RecipeSortOrder.name.sorted(all + [Self.recipe("avocado toast")], lastViewed: { _ in nil })
        #expect(sorted.map(\.title) == ["Apple pie", "avocado toast", "Bread", "Curry", "Dal"])
    }

    @Test("Recently Edited puts the newest first and unknown dates last")
    func byEdited() {
        let sorted = RecipeSortOrder.recentlyEdited.sorted(all, lastViewed: { _ in nil })
        #expect(sorted.map(\.title) == ["Bread", "Dal", "Apple pie", "Curry"])
    }

    @Test("Recently Viewed puts the last opened first, then the never-opened by name")
    func byViewed() {
        let history = RecipeViewHistory(defaults: InMemoryDefaults())
        history.recordView(of: dal, at: Self.now.addingTimeInterval(-50))
        history.recordView(of: bread, at: Self.now)

        let sorted = RecipeSortOrder.recentlyViewed.sorted(all, lastViewed: history.lastViewed)
        #expect(sorted.map(\.title) == ["Bread", "Dal", "Apple pie", "Curry"])
    }

    @Test("Views are remembered by file name, across launches")
    func historyPersists() {
        let defaults = InMemoryDefaults()
        RecipeViewHistory(defaults: defaults).recordView(of: bread, at: Self.now)

        let reloaded = RecipeViewHistory(defaults: defaults)
        let sameFileReloaded = RecipeFile(filePath: bread.filePath, recipe: bread.recipe)  // new id, as after a reload
        #expect(reloaded.lastViewed(sameFileReloaded) == Self.now)
    }

    @Test("The history drops the oldest views past its limit")
    func historyIsCapped() {
        let history = RecipeViewHistory(defaults: InMemoryDefaults())
        for i in 0...RecipeViewHistory.maxEntries {
            history.recordView(of: Self.recipe("R\(i)"), at: Self.now.addingTimeInterval(Double(i)))
        }
        #expect(history.lastViewed.count == RecipeViewHistory.maxEntries)
        #expect(history.lastViewed(Self.recipe("R0")) == nil)
    }

    @Test("The chosen order is remembered and applies to the list")
    func viewModelRemembersOrder() {
        let defaults = InMemoryDefaults()
        let store = RecipeStore()
        store.recipes = all
        let viewModel = RecipeListViewModel(recipeStore: store, defaults: defaults, viewHistory: RecipeViewHistory(defaults: InMemoryDefaults()))
        #expect(viewModel.sortOrder == .name)

        viewModel.sortOrder = .recentlyEdited
        #expect(viewModel.displayedRecipes.first?.title == "Bread")

        let reopened = RecipeListViewModel(recipeStore: store, defaults: defaults, viewHistory: RecipeViewHistory(defaults: InMemoryDefaults()))
        #expect(reopened.sortOrder == .recentlyEdited)
    }
}
