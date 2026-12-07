//
//  RecipeLibraryLoadingTests.swift
//  OpenCookbookTests
//
//  Regression tests for library loading and folder monitoring
//

import Testing
import Foundation
import RecipeMD
@testable import OpenCookbook

@Suite("Recipe Library Loading", .serialized)
@MainActor
struct RecipeLibraryLoadingTests {

    // MARK: - Helpers

    /// Minimal valid RecipeMD document
    static func markdown(title: String) -> String {
        """
        # \(title)

        ---

        - *1 cup* flour

        ---

        1. Mix it.
        """
    }

    func createTestDirectory(fileCount: Int = 0) -> URL {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RecipeLibraryLoadingTests_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        for index in 0..<fileCount {
            let url = tempDir.appendingPathComponent("recipe-\(index).md")
            try? Self.markdown(title: "Recipe \(index)").write(to: url, atomically: true, encoding: .utf8)
        }

        return tempDir
    }

    func cleanupTestDirectory(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    /// Poll until `condition` holds or the timeout elapses.
    func waitUntil(
        timeout: Duration = .seconds(5),
        _ condition: @MainActor () -> Bool
    ) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    // MARK: - Monitor Lifecycle

    /// The library container and the list view both loaded on appear, so the
    /// monitor was started twice in a row. Cancelling the first dispatch source
    /// closes its descriptor asynchronously, `open()` immediately hands the same
    /// number to the replacement source, and the stale cancel handler then
    /// closed the live descriptor — silently killing file monitoring.
    @Test("Monitoring the same folder twice keeps delivering file events")
    func remonitoringSameFolderKeepsEventsAlive() async throws {
        let dir = createTestDirectory()
        defer { cleanupTestDirectory(dir) }

        final class Box { var fired = false }
        let box = Box()

        let monitor = RecipeFileMonitor()
        monitor.onFilesChanged = { box.fired = true }

        monitor.startMonitoring(folder: dir)
        monitor.startMonitoring(folder: dir)
        defer { monitor.stopMonitoring() }

        try Self.markdown(title: "Late Arrival")
            .write(to: dir.appendingPathComponent("late.md"), atomically: true, encoding: .utf8)

        let fired = await waitUntil { box.fired }
        #expect(fired, "monitor stopped delivering events after being restarted on the same folder")
    }

    @Test("Restarting monitoring keeps the scanned file list intact")
    func remonitoringKeepsFileList() async throws {
        let dir = createTestDirectory(fileCount: 3)
        defer { cleanupTestDirectory(dir) }

        let monitor = RecipeFileMonitor()
        monitor.startMonitoring(folder: dir)
        monitor.startMonitoring(folder: dir)
        defer { monitor.stopMonitoring() }

        #expect(monitor.fileURLs.count == 3)
        #expect(monitor.monitoredFolder == dir)
    }

    // MARK: - Store Loading

    /// Reproduces the on-appear double load: both views call `loadRecipes` for
    /// the same folder, and afterwards the folder must still be monitored.
    @Test("Duplicate concurrent loads still leave the library watched")
    func duplicateLoadKeepsMonitoringAlive() async throws {
        let dir = createTestDirectory(fileCount: 2)
        defer { cleanupTestDirectory(dir) }

        let store = RecipeStore()
        async let first: Void = store.loadRecipes(from: dir)
        async let second: Void = store.loadRecipes(from: dir)
        _ = await (first, second)

        #expect(store.recipes.count == 2)
        #expect(store.isLoading == false)
        #expect(store.loadingProgress == nil)

        // A recipe added on disk must still be picked up by the monitor.
        try Self.markdown(title: "Added Later")
            .write(to: dir.appendingPathComponent("later.md"), atomically: true, encoding: .utf8)

        let noticed = await waitUntil { store.recipes.count == 3 }
        #expect(noticed, "file monitoring was lost after the duplicate on-appear load")
    }

    /// A library larger than the read window must drain completely — a bug in
    /// the sliding window would stall the pass with the progress counter stuck
    /// partway through, which is what a stuck "Loading 0 of N" looks like.
    @Test("A library larger than the read window loads every recipe")
    func libraryLargerThanReadWindowLoadsFully() async throws {
        let fileCount = RecipeStore.maxConcurrentFileReads * 4 + 3
        let dir = createTestDirectory(fileCount: fileCount)
        defer { cleanupTestDirectory(dir) }

        let store = RecipeStore()
        await store.loadRecipes(from: dir)
        defer { store.reset() }

        #expect(store.recipes.count == fileCount)
        #expect(store.parseErrors.isEmpty)
        #expect(store.loadingProgress == nil, "progress must be cleared once the pass completes")
        #expect(store.isLoading == false)
    }

    @Test("Reloading an unchanged library reuses the cache and still reports every recipe")
    func reloadReusesCache() async throws {
        let dir = createTestDirectory(fileCount: 5)
        defer { cleanupTestDirectory(dir) }

        let store = RecipeStore()
        await store.loadRecipes(from: dir)
        #expect(store.recipes.count == 5)

        // Second pass hits the modification-date cache for every file.
        await store.refreshRecipes()
        defer { store.reset() }

        #expect(store.recipes.count == 5)
        #expect(store.parseErrors.isEmpty)
    }

    /// The Recipes tab loads on every appear, such as when coming back from
    /// Settings. A folder that's already loaded shouldn't load again; the
    /// folder monitor keeps it current.
    @Test("Loading the folder that's already loaded does nothing")
    func loadingSameFolderAgainIsSkipped() async throws {
        let dir = createTestDirectory(fileCount: 2)
        defer { cleanupTestDirectory(dir) }

        let monitor = RecipeFileMonitor()
        let store = RecipeStore(fileMonitor: monitor)
        monitor.onFilesChanged = nil
        await store.loadRecipes(from: dir)
        defer { store.reset() }
        #expect(store.recipes.count == 2)

        // Only a second load would see this file, since the monitor is silenced.
        try Self.markdown(title: "Added Later")
            .write(to: dir.appendingPathComponent("later.md"), atomically: true, encoding: .utf8)
        await store.loadRecipes(from: dir)
        #expect(store.recipes.count == 2)

        // After a reset, such as switching folders, the folder loads again.
        store.reset()
        await store.loadRecipes(from: dir)
        #expect(store.recipes.count == 3)
    }

    @Test("Loading a different folder replaces the library")
    func loadingDifferentFolderLoads() async throws {
        let first = createTestDirectory(fileCount: 2)
        let second = createTestDirectory(fileCount: 3)
        defer { cleanupTestDirectory(first); cleanupTestDirectory(second) }

        let store = RecipeStore()
        await store.loadRecipes(from: first)
        defer { store.reset() }
        await store.loadRecipes(from: second)

        #expect(store.recipes.count == 3)
        #expect(store.loadedFolder == second)
    }

    // MARK: - Waiting on iCloud

    /// iCloud fills in a file that's already in the folder, which doesn't change
    /// the folder, so the monitor never reports it. The library stayed on
    /// "Loading recipes" until something else changed the folder.
    @Test("A recipe waiting on iCloud appears once it arrives, without a folder event")
    func waitingRecipeAppearsWithoutFolderEvent() async throws {
        let dir = createTestDirectory()
        defer { cleanupTestDirectory(dir) }
        let placeholder = dir.appendingPathComponent(".Soup.md.icloud")
        try Data().write(to: placeholder)

        let monitor = RecipeFileMonitor()
        let store = RecipeStore(fileMonitor: monitor)
        // No folder events, as when iCloud fills in a file in place.
        monitor.onFilesChanged = nil
        await store.loadRecipes(from: dir)
        defer { store.reset() }

        #expect(store.recipes.isEmpty)
        #expect(store.pendingDownloadCount == 1)

        try FileManager.default.removeItem(at: placeholder)
        try Self.markdown(title: "Soup")
            .write(to: dir.appendingPathComponent("Soup.md"), atomically: true, encoding: .utf8)

        let arrived = await waitUntil(timeout: .seconds(8)) { store.recipes.count == 1 }
        #expect(arrived, "the library never noticed the downloaded recipe")
        #expect(store.pendingDownloadCount == 0)
    }

    @Test("A local file counts as downloaded; a missing one doesn't")
    func hasDownloaded() throws {
        let dir = createTestDirectory(fileCount: 1)
        defer { cleanupTestDirectory(dir) }

        #expect(RecipeStore.hasDownloaded(dir.appendingPathComponent("recipe-0.md")))
        #expect(!RecipeStore.hasDownloaded(dir.appendingPathComponent("missing.md")))
    }
}
