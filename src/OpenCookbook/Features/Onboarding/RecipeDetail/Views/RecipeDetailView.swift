//
//  RecipeDetailView.swift
//  OpenCookbook
//
//  Displays full recipe content using MarkdownUI
//

import MarkdownUI
import SwiftUI
import RecipeMD
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct RecipeDetailView: View {
    let recipeFile: RecipeFile
    var recipeStore: RecipeStore?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var markdownContent: String?
    @State private var loadError: Error?
    @State private var currentRecipeFile: RecipeFile?
    @State private var showDeleteConfirmation = false
    @State private var deleteError: Error?
    @State private var showDeleteError = false
    @State private var recipeToEdit: RecipeFile?
    @State private var showCopiedToast = false
    @State private var showShareSheet = false

    private let parser = RecipeFileParser()
    private let serializer = RecipeFileSerializer()

    /// Latest recipe from the store (reflects bulk edits immediately),
    /// falling back to the locally-tracked copy or the navigation snapshot.
    private var displayedRecipeFile: RecipeFile {
        if let store = recipeStore,
           let latest = store.recipes.first(where: { $0.id == recipeFile.id }) {
            return latest
        }
        return currentRecipeFile ?? recipeFile
    }

    var body: some View {
        Group {
            if let content = markdownContent {
                if horizontalSizeClass == .regular {
                    // iPad: RecipeDetailContent handles its own scrolling
                    RecipeDetailContent(
                        recipeFile: displayedRecipeFile,
                        markdownContent: content
                    )
                } else {
                    // iPhone: Wrap in ScrollView
                    ScrollView {
                        RecipeDetailContent(
                            recipeFile: displayedRecipeFile,
                            markdownContent: content
                        )
                    }
                }
            } else if let error = loadError {
                ScrollView {
                    errorView(error)
                }
            } else {
                ScrollView {
                    loadingView
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Centered app icon (iPad/macOS only)
            if horizontalSizeClass == .regular {
                ToolbarItem(placement: .principal) {
                    Image("AppIconSmall")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("Open Cookbook")
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                // Share button - shares recipe as .recipe.md file attachment
                Button {
                    showShareSheet = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share Recipe")

                // More menu
                if recipeStore != nil {
                    Menu {
                        Button {
                            loadFullRecipeAndEdit()
                        } label: {
                            Label("Edit Recipe", systemImage: "pencil")
                        }

                        Button {
                            copyRecipeToClipboard()
                        } label: {
                            Label("Copy Recipe", systemImage: "doc.on.doc")
                        }

                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            Label("Delete Recipe", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More options")
                }
            }
        }
        .fullScreenCover(item: $recipeToEdit) { fullRecipeFile in
            if let store = recipeStore {
                RecipeFormView(
                    viewModel: RecipeFormViewModel(mode: .edit(fullRecipeFile)),
                    recipeStore: store,
                    tagFrequencies: RecipeSearchService.computeTagFrequencies(from: store.recipes),
                    onSave: { savedRecipeFile in
                        currentRecipeFile = savedRecipeFile
                    }
                )
            }
        }
        .confirmationDialog(
            "Delete Recipe?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                Task {
                    await deleteRecipe()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Are you sure you want to delete \"\(recipeFile.title)\"? This action cannot be undone.")
        }
        .alert("Error Deleting Recipe", isPresented: $showDeleteError) {
            Button("OK") {}
        } message: {
            if let error = deleteError {
                Text(error.localizedDescription)
            }
        }
        .sheet(isPresented: $showShareSheet) {
            #if canImport(UIKit)
            RecipeShareSheet(
                title: displayedRecipeFile.title,
                markdown: serializer.serialize(displayedRecipeFile)
            )
            .presentationDetents([.medium, .large])
            #endif
        }
        .task(id: recipeFile.id) {
            // Reset state when recipe changes
            markdownContent = nil
            loadError = nil
            currentRecipeFile = recipeFile
            await loadRecipeContent()
        }
        .onReceive(NotificationCenter.default.publisher(for: .recipeDidUpdate)) { notification in
            guard let updatedID = notification.object as? UUID,
                  updatedID == recipeFile.id else { return }
            Task {
                await loadRecipeContent()
            }
        }
        .overlay(alignment: .bottom) {
            if showCopiedToast {
                Text("Recipe copied")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 32)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            withAnimation { showCopiedToast = false }
                        }
                    }
            }
        }
        .animation(.easeInOut, value: showCopiedToast)
    }

    // MARK: - Content Loading

    private func loadRecipeContent() async {
        do {
            let fileToLoad = currentRecipeFile?.filePath ?? recipeFile.filePath
            let data = try fileToLoad.withSecurityScopedAccess {
                try Data(contentsOf: fileToLoad)
            }
            guard let content = String(data: data, encoding: .utf8) else {
                throw RecipeParseError.encodingError
            }

            await MainActor.run {
                self.markdownContent = content
            }
        } catch {
            await MainActor.run {
                self.loadError = error
            }
        }
    }

    // MARK: - Edit

    private func loadFullRecipeAndEdit() {
        let existing = currentRecipeFile ?? recipeFile
        let fileURL = existing.filePath

        // Parse fresh from disk, but keep the store's ID — a new ID would
        // detach this view and the list selection from the saved recipe
        let parsed = fileURL.withSecurityScopedAccess {
            try? parser.parse(from: fileURL)
        }
        recipeToEdit = parsed.map {
            RecipeFile(id: existing.id, filePath: fileURL, recipe: $0.recipe, fileModifiedDate: $0.fileModifiedDate)
        } ?? existing
    }

    // MARK: - Copy

    private func copyRecipeToClipboard() {
        let markdown = serializer.serialize(displayedRecipeFile)
        #if canImport(UIKit)
        UIPasteboard.general.string = markdown
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        #endif
        showCopiedToast = true
    }

    // MARK: - Delete

    private func deleteRecipe() async {
        guard let store = recipeStore else { return }

        do {
            try await store.deleteRecipe(currentRecipeFile ?? recipeFile)
            await MainActor.run {
                dismiss()
            }
        } catch {
            await MainActor.run {
                deleteError = error
                showDeleteError = true
            }
        }
    }

    // MARK: - Subviews

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Loading recipe...")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 100)
    }

    private func errorView(_ error: Error) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)

            Text("Unable to load recipe")
                .font(.headline)

            Text(error.localizedDescription)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 100)
    }
}

// MARK: - Preview

#Preview("Recipe Detail") {
    NavigationStack {
        RecipeDetailView(
            recipeFile: RecipeFile(
                filePath: URL(fileURLWithPath: "/example/recipe.md"),
                recipe: Recipe(title: "Chocolate Chip Cookies")
            )
        )
    }
}

#Preview("Recipe Detail - With Content") {
    // Create a temporary file for preview
    let tempDir = FileManager.default.temporaryDirectory
    let tempFile = tempDir.appendingPathComponent("preview-recipe.md")

    let sampleContent = """
    # Chocolate Chip Cookies

    Classic homemade chocolate chip cookies with a chewy center.

    *dessert, baking, quick*

    **makes 24 cookies**

    ---

    - *2 1/4 cups* all-purpose flour
    - *1 tsp* baking soda
    - *1 cup* butter, softened
    - *2 cups* chocolate chips

    ---

    1. Preheat oven to 375°F
    2. Mix flour and baking soda
    3. Cream butter and sugars
    4. Combine and bake for 10-12 minutes
    """

    try? sampleContent.write(to: tempFile, atomically: true, encoding: .utf8)

    return NavigationStack {
        RecipeDetailView(
            recipeFile: RecipeFile(
                filePath: tempFile,
                recipe: Recipe(title: "Chocolate Chip Cookies")
            )
        )
    }
}
