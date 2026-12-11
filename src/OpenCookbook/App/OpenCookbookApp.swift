//
//  OpenCookbookApp.swift
//  OpenCookbook
//
//  Created by David Bettis on 1/6/26.
//

import SwiftUI

@main
struct OpenCookbookApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var folderManager = FolderManager()
    @State private var sharedKeyCoordinator = SharedKeyCoordinator()
    @State private var showError: FolderError?
    @State private var importError: Error?
    @State private var showImportError = false

    /// Key for queuing recipe markdown in AppStorage when app isn't onboarded yet
    private static let pendingRecipeKey = "pendingImportRecipeMarkdown"

    var body: some Scene {
        WindowGroup {
            Group {
                if folderManager.selectedFolderURL != nil {
                    // Main app with tabs
                    MainTabView()
                        .environment(folderManager)
                } else {
                    OnboardingView(folderManager: folderManager)
                }
            }
            // Inside .environment so the host can read the coordinator. An invitation
            // opened during onboarding waits in memory and appears once a folder is
            // chosen. Sheets attach their own hosts, so one that arrives while a
            // sheet is open appears over it.
            .sharedKeyHost(isEnabled: folderManager.selectedFolderURL != nil)
            .keyShareCleanup()
            .environment(sharedKeyCoordinator)
            .onAppear {
                sharedKeyCoordinator.becomeCurrent()

                reloadSavedFolder()

                // Check for queued recipe from before onboarding
                loadQueuedRecipe()
            }
            .onOpenURL { url in
                handleIncomingURL(url)
            }
            .alert(
                "Folder Unavailable",
                isPresented: .constant(showError != nil),
                presenting: showError
            ) { error in
                if error == .folderNotFound || error == .invalidBookmark {
                    Button("Try Again") {
                        showError = nil
                        reloadSavedFolder()
                    }
                    Button("Choose Another Folder", role: .cancel) {
                        showError = nil
                    }
                } else {
                    Button("OK") {
                        showError = nil
                    }
                }
            } message: { error in
                Text(error.errorDescription ?? "An unknown error occurred")
            }
            .alert("Import Error", isPresented: $showImportError) {
                Button("OK") {}
            } message: {
                if let error = importError {
                    Text(error.localizedDescription)
                }
            }
        }
    }

    /// Opens the saved folder, or explains why it can't. The saved folder is kept
    /// either way, so Try Again works once the folder is available.
    private func reloadSavedFolder() {
        do {
            try folderManager.loadSavedFolder()
        } catch let error as FolderError {
            // Shown after the current alert closes, so a repeat failure still appears.
            Task { @MainActor in showError = error }
        } catch {
            // Ignore other errors on launch
        }
    }

    // MARK: - Incoming File Handling

    private func handleIncomingURL(_ url: URL) {
        do {
            let incoming = try IncomingRecipeHandler.handleIncomingFile(at: url)

            if folderManager.selectedFolderURL != nil {
                // Store on FolderManager so the recipe list picks it up
                folderManager.pendingImportMarkdown = incoming.markdown
            } else {
                // Not onboarded yet — queue the markdown for later
                UserDefaults.standard.set(incoming.markdown, forKey: Self.pendingRecipeKey)
            }
        } catch {
            importError = error
            showImportError = true
        }
    }

    /// Check for a queued recipe that arrived before the user finished onboarding.
    private func loadQueuedRecipe() {
        guard folderManager.selectedFolderURL != nil,
              let markdown = UserDefaults.standard.string(forKey: Self.pendingRecipeKey) else {
            return
        }

        // Clear the queue regardless of parse outcome
        UserDefaults.standard.removeObject(forKey: Self.pendingRecipeKey)

        do {
            let _ = try IncomingRecipeHandler.handleIncomingMarkdown(markdown)
            folderManager.pendingImportMarkdown = markdown
        } catch {
            importError = error
            showImportError = true
        }
    }
}
