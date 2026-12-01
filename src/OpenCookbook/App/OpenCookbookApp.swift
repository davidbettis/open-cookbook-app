//
//  OpenCookbookApp.swift
//  OpenCookbook
//
//  Created by David Bettis on 1/6/26.
//

import SwiftUI

@main
struct OpenCookbookApp: App {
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
                    OnboardingView(folderManager: folderManager) { }
                }
            }
            .environment(sharedKeyCoordinator)
            .onAppear {
                // Load saved folder on launch
                do {
                    try folderManager.loadSavedFolder()
                } catch let error as FolderError {
                    showError = error
                } catch {
                    // Ignore other errors on launch
                }

                // Check for queued recipe from before onboarding
                loadQueuedRecipe()
            }
            // Attached to the Group so a link that arrives during onboarding
            // waits in memory and appears once a folder is chosen.
            .sheet(item: pendingSharedKeyBinding) { payload in
                ConfirmSharedKeyView(payload: payload)
                    .environment(sharedKeyCoordinator)
            }
            .alert(
                "Shared Key",
                isPresented: sharedKeyLinkErrorBinding,
                presenting: sharedKeyCoordinator.linkError
            ) { _ in
                Button("OK") {
                    sharedKeyCoordinator.linkError = nil
                }
            } message: { error in
                Text(error.errorDescription ?? "This link isn't a valid Open Cookbook key.")
            }
            .onOpenURL { url in
                guard !sharedKeyCoordinator.handle(url) else { return }
                handleIncomingURL(url)
            }
            .alert(
                "Folder Error",
                isPresented: .constant(showError != nil),
                presenting: showError
            ) { error in
                Button("OK") {
                    showError = nil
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

    // MARK: - Shared Key Links

    /// Shows a pending shared key only once a folder has been chosen.
    private var pendingSharedKeyBinding: Binding<SharedKeyPayload?> {
        Binding(
            get: {
                folderManager.selectedFolderURL != nil ? sharedKeyCoordinator.pendingPayload : nil
            },
            set: { sharedKeyCoordinator.pendingPayload = $0 }
        )
    }

    private var sharedKeyLinkErrorBinding: Binding<Bool> {
        Binding(
            get: { sharedKeyCoordinator.linkError != nil },
            set: { if !$0 { sharedKeyCoordinator.linkError = nil } }
        )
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
