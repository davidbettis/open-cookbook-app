//
//  RecipeFileMonitor.swift
//  OpenCookbook
//
//  Monitors a folder for recipe file changes using DispatchSource
//

import Foundation

/// Monitors a folder for .md recipe files and notifies on changes
@MainActor
@Observable
class RecipeFileMonitor {

    // MARK: - Properties

    /// List of .md file URLs in the monitored folder
    private(set) var fileURLs: [URL] = []

    /// Currently monitored folder URL
    private(set) var monitoredFolder: URL?

    /// Callback for file changes
    var onFilesChanged: (() -> Void)?

    /// File descriptor for the monitored folder
    private var folderDescriptor: Int32 = -1

    /// DispatchSource for folder monitoring
    private var folderSource: DispatchSourceFileSystemObject?

    /// Debounce task for batching file system events
    private var debounceTask: Task<Void, Never>?

    /// Debounce interval in milliseconds
    private let debounceInterval: UInt64 = 500

    // MARK: - Public Methods

    /// Start monitoring a folder for changes
    /// - Parameter folder: The folder URL to monitor
    func startMonitoring(folder: URL) {
        // Already watching this folder — just re-scan. Tearing down a live
        // source and immediately rebuilding it is unsafe: `cancel()` closes the
        // descriptor asynchronously, `open()` hands the same number straight
        // back, and the stale cancel handler then closes the new source's
        // descriptor. Callers do re-enter here (the library container and the
        // list view both load on appear).
        if monitoredFolder == folder, folderSource != nil {
            scanFolder()
            return
        }

        // Stop any existing monitoring
        stopMonitoring()

        monitoredFolder = folder
        scanFolder()

        // Set up file system monitoring
        setupFolderMonitoring(folder: folder)
    }

    /// Stop monitoring the current folder
    func stopMonitoring() {
        // Cancel any pending debounce
        debounceTask?.cancel()
        debounceTask = nil

        // Stop the dispatch source. Its cancel handler owns the descriptor and
        // closes it; closing here as well would risk closing a descriptor that
        // `open()` has already handed out to a newer source.
        folderSource?.cancel()
        folderSource = nil
        folderDescriptor = -1

        monitoredFolder = nil
        fileURLs = []
    }

    /// Manually scan the folder for .md files
    /// - Returns: Array of .md file URLs
    @discardableResult
    func scanFolder() -> [URL] {
        guard let folder = monitoredFolder else {
            fileURLs = []
            return []
        }

        return folder.withSecurityScopedAccess {
            do {
                let contents = try FileManager.default.contentsOfDirectory(
                    at: folder,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: []
                )

                // Filter for .md files and sort by name
                fileURLs = Self.recipeURLs(in: contents)

                return fileURLs
            } catch {
                #if DEBUG
                print("[RecipeFileMonitor] Error scanning folder: \(error.localizedDescription)")
                #endif
                fileURLs = []
                return []
            }
        }
    }

    /// The .md files in a folder listing, sorted by name. A recipe iCloud hasn't
    /// downloaded yet can appear as a hidden placeholder, ".Name.md.icloud"; it's
    /// listed as "Name.md" so the store can ask iCloud for it.
    nonisolated static func recipeURLs(in contents: [URL]) -> [URL] {
        let urls = contents.compactMap { url -> URL? in
            let name = url.lastPathComponent
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                let realName = String(name.dropFirst().dropLast(".icloud".count))
                guard (realName as NSString).pathExtension.lowercased() == "md" else { return nil }
                return url.deletingLastPathComponent().appendingPathComponent(realName)
            }
            guard !name.hasPrefix("."), url.pathExtension.lowercased() == "md" else { return nil }
            return url
        }
        return Array(Set(urls)).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    // MARK: - Private Methods

    /// Set up DispatchSource monitoring for the folder
    private func setupFolderMonitoring(folder: URL) {
        // Start accessing security-scoped resource for monitoring
        let didStartAccess = folder.startAccessingSecurityScopedResource()

        // Open the folder for monitoring
        let descriptor = open(folder.path, O_EVTONLY)

        if didStartAccess {
            folder.stopAccessingSecurityScopedResource()
        }

        guard descriptor >= 0 else {
            #if DEBUG
            print("[RecipeFileMonitor] Failed to open folder for monitoring")
            #endif
            return
        }

        folderDescriptor = descriptor

        // Create dispatch source for file system events
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .delete, .rename, .extend],
            queue: .main
        )

        source.setEventHandler { [weak self] in
            self?.handleFolderChange()
        }

        // Capture the descriptor by value: this handler owns exactly the one it
        // was created with, never whatever `folderDescriptor` happens to hold
        // by the time the cancellation is delivered.
        source.setCancelHandler {
            close(descriptor)
        }

        source.resume()
        folderSource = source
    }

    /// Handle folder change events with debouncing
    private func handleFolderChange() {
        // Cancel any existing debounce task
        debounceTask?.cancel()

        // Create new debounce task
        debounceTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: (self?.debounceInterval ?? 500) * 1_000_000)
            } catch {
                // Task was cancelled
                return
            }

            guard !Task.isCancelled else { return }

            await MainActor.run { [weak self] in
                self?.onFilesChanged?()
            }
        }
    }

}
