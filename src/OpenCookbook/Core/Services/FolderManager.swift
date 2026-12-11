//
//  FolderManager.swift
//  OpenCookbook
//
//  Created by Claude Code on 1/6/26.
//

import Foundation
import SwiftUI

/// Errors that can occur during folder management operations
enum FolderError: LocalizedError {
    case folderNotFound
    case permissionDenied
    case iCloudUnavailable
    case invalidBookmark
    case folderCreationFailed

    var errorDescription: String? {
        switch self {
        case .folderNotFound:
            return "Couldn't find your recipe folder. If it's on a drive or in iCloud Drive, make sure it's available, then try again. Or choose another folder."
        case .permissionDenied:
            return "Permission denied to access the folder. Please check your iCloud Drive settings."
        case .iCloudUnavailable:
            return "iCloud Drive is off. In the Settings app, sign in to iCloud and turn on iCloud Drive, then try again."
        case .invalidBookmark:
            return "Couldn't open your recipe folder. If it's on a drive or in iCloud Drive, make sure it's available, then try again. Or choose another folder."
        case .folderCreationFailed:
            return "Couldn't create the folder. Free up some space, then try again."
        }
    }
}

/// Manages the user's selected iCloud Drive folder for recipe storage
@Observable
final class FolderManager {

    // MARK: - Properties

    /// The currently selected folder URL
    var selectedFolderURL: URL?

    /// Pending recipe markdown from an incoming file (onOpenURL).
    /// Set by the app entry point; consumed by the recipe list views.
    var pendingImportMarkdown: String?

    /// A user-friendly description of the selected folder location
    var selectedFolderDisplayName: String? {
        guard let url = selectedFolderURL else { return nil }

        let path = url.path

        // Check for iCloud Drive paths
        // iOS: ~/Library/Mobile Documents/com~apple~CloudDocs/
        // macOS: ~/Library/Mobile Documents/com~apple~CloudDocs/
        if path.contains("com~apple~CloudDocs") {
            // Extract the relative path after CloudDocs
            if let range = path.range(of: "com~apple~CloudDocs/") {
                let relativePath = String(path[range.upperBound...])
                if relativePath.isEmpty {
                    return "iCloud Drive"
                }
                return "iCloud Drive › \(relativePath)"
            } else if path.hasSuffix("com~apple~CloudDocs") {
                return "iCloud Drive"
            }
        }

        if let name = Self.appContainerDisplayName(forPath: path) {
            return name
        }

        // Check for other Mobile Documents paths (third-party app containers)
        if path.contains("Mobile Documents") {
            return "iCloud Drive › \(url.lastPathComponent)"
        }

        // Local storage - show just the folder name with device indicator
        #if os(macOS)
        return "On My Mac › \(url.lastPathComponent)"
        #else
        if UIDevice.current.userInterfaceIdiom == .pad {
            return "On My iPad › \(url.lastPathComponent)"
        } else {
            return "On My iPhone › \(url.lastPathComponent)"
        }
        #endif
    }

    /// Whether the selected folder is in iCloud Drive
    var isCloudFolder: Bool {
        guard let url = selectedFolderURL else { return false }
        let path = url.path
        return path.contains("com~apple~CloudDocs") || path.contains("Mobile Documents")
    }

    /// Bookmark data for security-scoped resource access
    var folderBookmark: Data?

    /// Whether this is the user's first launch (no folder selected yet)
    var isFirstLaunch: Bool {
        !hasSelectedFolder()
    }

    /// Whether the app is running on macOS (including iOS apps on Mac)
    private let isRunningOnMac: Bool = {
        #if os(macOS)
        return true
        #else
        if #available(iOS 14.0, *) {
            return ProcessInfo.processInfo.isiOSAppOnMac
        }
        return false
        #endif
    }()

    /// Whether we're currently accessing the security-scoped resource
    private var isAccessingSecurityScopedResource = false

    // MARK: - Initialization

    init() {
        // Load saved folder on initialization
        try? loadSavedFolder()
    }

    // MARK: - Public Methods

    /// Saves the selected folder URL with security-scoped bookmark
    /// - Parameter url: The folder URL to save
    /// - Throws: Error if bookmark creation or save fails
    func saveFolder(_ url: URL) throws {
        let bookmarkData: Data
        #if os(macOS)
        // Native macOS app
        bookmarkData = try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        #else
        // iOS app - use different options when running on Mac vs iPhone/iPad
        if isRunningOnMac {
            // iOS app running on Mac needs security scope for proper file access
            bookmarkData = try url.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } else {
            bookmarkData = try url.bookmarkData(
                options: .minimalBookmark,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        }
        #endif
        UserDefaults.standard.set(bookmarkData, forKey: "selectedFolderBookmark")
        self.selectedFolderURL = url
        self.folderBookmark = bookmarkData

        // Start accessing security-scoped resource to maintain access
        // after the document picker's defer block stops its access
        if url.startAccessingSecurityScopedResource() {
            isAccessingSecurityScopedResource = true
        }
    }

    /// Loads the previously saved folder URL from UserDefaults
    /// - Returns: The saved folder URL, or nil if none exists
    /// - Throws: Error if bookmark is invalid or folder is inaccessible
    @discardableResult
    func loadSavedFolder() throws -> URL? {
        guard let bookmarkData = UserDefaults.standard.data(forKey: "selectedFolderBookmark") else {
            return nil
        }

        do {
            var isStale = false
            let url: URL
            #if os(macOS)
            // Native macOS app
            url = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            #else
            // iOS app - use different options when running on Mac vs iPhone/iPad
            if isRunningOnMac {
                url = try URL(
                    resolvingBookmarkData: bookmarkData,
                    options: [],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                )
            } else {
                url = try URL(
                    resolvingBookmarkData: bookmarkData,
                    options: .withoutUI,
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                )
            }
            #endif

            // Start accessing security-scoped resource (required on macOS)
            if url.startAccessingSecurityScopedResource() {
                isAccessingSecurityScopedResource = true
            }

            // Verify the folder still exists
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                // Keep the bookmark: the folder may only be unavailable for now, such
                // as on a drive that isn't connected. Choosing a new folder replaces it.
                if isAccessingSecurityScopedResource {
                    url.stopAccessingSecurityScopedResource()
                    isAccessingSecurityScopedResource = false
                }
                throw FolderError.folderNotFound
            }

            // If bookmark is stale, re-save to refresh it
            if isStale {
                try saveFolder(url)
            }

            self.selectedFolderURL = url
            self.folderBookmark = bookmarkData
            return url
        } catch let error as FolderError {
            // Re-throw our custom errors
            throw error
        } catch {
            // Kept for the same reason: resolving can fail while the folder is unavailable.
            throw FolderError.invalidBookmark
        }
    }

    /// Checks if a folder has been selected and saved
    /// - Returns: True if a folder is currently selected
    func hasSelectedFolder() -> Bool {
        return UserDefaults.standard.data(forKey: "selectedFolderBookmark") != nil
    }

    /// Clears the saved folder selection
    func clearSavedFolder() {
        stopAccessingFolder()
        UserDefaults.standard.removeObject(forKey: "selectedFolderBookmark")
        selectedFolderURL = nil
        folderBookmark = nil
    }

    /// Stops accessing the security-scoped resource
    func stopAccessingFolder() {
        if isAccessingSecurityScopedResource, let url = selectedFolderURL {
            url.stopAccessingSecurityScopedResource()
            isAccessingSecurityScopedResource = false
        }
    }

    /// Creates a default local folder at Documents/OpenCookbook and persists the selection
    /// - Returns: The URL of the created folder
    /// - Throws: `FolderError.folderCreationFailed` if directory creation fails
    func createDefaultLocalFolder() throws -> URL {
        guard let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw FolderError.folderCreationFailed
        }
        let folderURL = documentsURL.appendingPathComponent("Recipes", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        } catch {
            throw FolderError.folderCreationFailed
        }
        try saveFolder(folderURL)
        return folderURL
    }

    /// The app's iCloud container. Its Documents folder shows in iCloud Drive as
    /// "Open Cookbook", named by NSUbiquitousContainers in Info.plist.
    static let iCloudContainerID = "iCloud.com.opencookbook.OpenCookbook"

    /// Selects the Recipes folder in the app's own iCloud Drive folder, creating it if
    /// needed. It shows in Files as iCloud Drive › Open Cookbook › Recipes.
    /// - Throws: `FolderError.iCloudUnavailable` if iCloud is off or the container can't be reached,
    ///           `FolderError.folderCreationFailed` if the folder can't be created
    @MainActor @discardableResult
    func createDefaultiCloudFolder() async throws -> URL {
        // Asking for the container is the real test of whether iCloud Drive is on:
        // `ubiquityIdentityToken` can be nil while signed in, notably on a simulator.
        // Apple asks that this be called off the main thread: the first call can
        // take a while as it sets up the container.
        let containerID = Self.iCloudContainerID
        let containerURL = await Task.detached {
            FileManager.default.url(forUbiquityContainerIdentifier: containerID)
        }.value
        guard let folderURL = containerURL?
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("Recipes", isDirectory: true) else {
            throw FolderError.iCloudUnavailable
        }
        do {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        } catch {
            throw FolderError.folderCreationFailed
        }
        try saveFolder(folderURL)
        return folderURL
    }

    /// The display name for a folder inside the app's iCloud container:
    /// "iCloud Drive › Open Cookbook", plus any subfolders. Nil for other paths.
    static func appContainerDisplayName(forPath path: String) -> String? {
        let containerDocuments = "Mobile Documents/" + iCloudContainerID.replacingOccurrences(of: ".", with: "~") + "/Documents"
        guard let range = path.range(of: containerDocuments) else { return nil }
        let rest = path[range.upperBound...].split(separator: "/")
        return (["iCloud Drive", "Open Cookbook"] + rest.map(String.init)).joined(separator: " › ")
    }
}
