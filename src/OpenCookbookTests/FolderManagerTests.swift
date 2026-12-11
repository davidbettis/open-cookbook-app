//
//  FolderManagerTests.swift
//  OpenCookbookTests
//
//  Created by Claude Code on 1/6/26.
//

import Testing
import Foundation
@testable import OpenCookbook

/// One at a time: every FolderManager shares the saved-folder setting.
@Suite(.serialized)
struct FolderManagerTests {

    @Test func initializesWithNoSelectedFolder() async throws {
        // Given: A fresh instance
        let manager = FolderManager()

        // Then: No folder should be selected initially
        #expect(manager.selectedFolderURL == nil)
        #expect(manager.folderBookmark == nil)
    }

    @Test func isFirstLaunchReturnsTrueWhenNoFolderSelected() async throws {
        // Given: A fresh instance with no saved folder
        UserDefaults.standard.removeObject(forKey: "selectedFolderBookmark")
        let manager = FolderManager()

        // Then: Should be first launch
        #expect(manager.isFirstLaunch == true)
    }

    @Test func hasSelectedFolderReturnsFalseInitially() async throws {
        // Given: A fresh instance with no saved folder
        UserDefaults.standard.removeObject(forKey: "selectedFolderBookmark")
        let manager = FolderManager()

        // Then: Should return false
        #expect(manager.hasSelectedFolder() == false)
    }

    @Test func clearSavedFolderRemovesBookmark() async throws {
        // Given: A manager instance
        let manager = FolderManager()

        // When: Clearing saved folder
        manager.clearSavedFolder()

        // Then: All folder data should be nil
        #expect(manager.selectedFolderURL == nil)
        #expect(manager.folderBookmark == nil)
        #expect(UserDefaults.standard.data(forKey: "selectedFolderBookmark") == nil)
    }

    @Test func createDefaultLocalFolderReturnsURLWithCorrectLastComponent() async throws {
        UserDefaults.standard.removeObject(forKey: "selectedFolderBookmark")
        let manager = FolderManager()

        let url = try manager.createDefaultLocalFolder()

        #expect(url.lastPathComponent == "Recipes")
        #expect(FileManager.default.fileExists(atPath: url.path))

        // Cleanup
        manager.clearSavedFolder()
    }

    @Test func createDefaultLocalFolderIsIdempotent() async throws {
        UserDefaults.standard.removeObject(forKey: "selectedFolderBookmark")
        let manager = FolderManager()

        let url1 = try manager.createDefaultLocalFolder()
        let url2 = try manager.createDefaultLocalFolder()

        #expect(url1 == url2)

        // Cleanup
        manager.clearSavedFolder()
    }

    @MainActor
    @Test func createDefaultiCloudFolderUsesContainerOrSaysUnavailable() async throws {
        UserDefaults.standard.removeObject(forKey: "selectedFolderBookmark")
        let manager = FolderManager()

        // Where iCloud Drive is on, this sets up the real folder instead.
        do {
            let url = try await manager.createDefaultiCloudFolder()
            #expect(FolderManager.appContainerDisplayName(forPath: url.path) == "iCloud Drive › Open Cookbook › Recipes")
            manager.clearSavedFolder()
        } catch {
            #expect(error as? FolderError == .iCloudUnavailable)
        }
    }

    // MARK: - App iCloud folder name

    private static let containerDocuments =
        "/private/var/mobile/Library/Mobile Documents/iCloud~com~opencookbook~OpenCookbook/Documents"

    @Test func appContainerShowsAsOpenCookbook() {
        #expect(FolderManager.appContainerDisplayName(forPath: Self.containerDocuments) == "iCloud Drive › Open Cookbook")
    }

    @Test func appContainerSubfolderKeepsItsPath() {
        #expect(FolderManager.appContainerDisplayName(forPath: Self.containerDocuments + "/Desserts")
            == "iCloud Drive › Open Cookbook › Desserts")
    }

    @Test func otherFoldersAreNotTheAppContainer() {
        #expect(FolderManager.appContainerDisplayName(
            forPath: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Recipes") == nil)
        #expect(FolderManager.appContainerDisplayName(
            forPath: "/private/var/mobile/Library/Mobile Documents/iCloud~com~other~App/Documents") == nil)
        #expect(FolderManager.appContainerDisplayName(forPath: "/var/mobile/Containers/Data/Documents/Recipes") == nil)
    }

    @Test func missingFolderKeepsSavedChoice() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolderManagerTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manager = FolderManager()
        try manager.saveFolder(folder)
        defer { manager.clearSavedFolder() }

        // A test can't unplug a drive, so remove the folder instead. Resolving then
        // fails one way or the other; either way the saved choice must survive.
        try FileManager.default.removeItem(at: folder)
        #expect(throws: FolderError.self) { try manager.loadSavedFolder() }
        #expect(manager.hasSelectedFolder())

        // Choosing another folder replaces it.
        let other = FileManager.default.temporaryDirectory
            .appendingPathComponent("FolderManagerTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: other) }
        try manager.saveFolder(other)
        #expect(try manager.loadSavedFolder()?.standardizedFileURL.path == other.standardizedFileURL.path)
    }
}
