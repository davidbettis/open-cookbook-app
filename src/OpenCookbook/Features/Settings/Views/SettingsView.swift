//
//  SettingsView.swift
//  OpenCookbook
//
//  Created by Claude Code on 1/6/26.
//

import SwiftUI

struct SettingsView: View {
    @Environment(FolderManager.self) private var folderManager
    @AppStorage("autoNumberInstructions") private var autoNumberInstructions = true
    @AppStorage("amountDisplayFormat") private var amountDisplayFormat: String = AmountDisplayFormat.original.rawValue
    @AppStorage("importProvider") private var importProvider: String = "claude"
    @AppStorage("claudeModel") private var claudeModelRawValue: String = AnthropicAPIService.ClaudeModel.defaultModel.rawValue
    private let keyStore: any ImportKeyStoring = ImportKeyStore()
    @State private var showFolderPicker = false
    @State private var showChangeConfirmation = false
    @State private var selectedURL: URL?
    @State private var isLoadingSamples = false
    @State private var showSampleLoadError = false
    @State private var sampleLoadError: Error?
    @State private var samplesLoadedCount = 0
    @State private var showSamplesSuccess = false
    @State private var iCloudFolderError: String?
    @State private var showiCloudOff = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Recipe Folder")
                            .font(.headline)
                        if let displayName = folderManager.selectedFolderDisplayName {
                            Label(displayName, systemImage: folderManager.isCloudFolder ? "icloud" : "folder")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        } else {
                            Text("No folder selected")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)

                    Button("Change Folder Location") {
                        showChangeConfirmation = true
                    }
                    .foregroundStyle(.blue)
                } header: {
                    Text("Storage")
                }

                Section {
                    Toggle("Auto-number Instructions", isOn: $autoNumberInstructions)
                } header: {
                    Text("Display")
                } footer: {
                    Text("Numbers the steps of recipes that don't number them.")
                }

                Section {
                    Picker("Amount Format", selection: $amountDisplayFormat) {
                        Text("Original").tag(AmountDisplayFormat.original.rawValue)
                        Text("Decimal").tag(AmountDisplayFormat.decimal.rawValue)
                        Text("Fraction").tag(AmountDisplayFormat.fraction.rawValue)
                    }
                } footer: {
                    Text("Original shows amounts as written in the recipe.")
                }

                importRecipeSection

                #if DEBUG
                Section {
                    Button {
                        loadSampleRecipes()
                    } label: {
                        HStack {
                            if isLoadingSamples {
                                ProgressView()
                                    .scaleEffect(0.8)
                                    .padding(.trailing, 4)
                            }
                            Text("Load Sample Recipes")
                        }
                    }
                    .disabled(isLoadingSamples)
                } header: {
                    Text("Testing")
                } footer: {
                    Text("Adds 5 sample recipes to your recipe folder.")
                }
                #endif

                Section {
                    Link(destination: URL(string: "mailto:opencookbook@davidbettis.com?subject=OpenCookbook%20Feedback")!) {
                        HStack {
                            Label("Send Feedback", systemImage: "envelope")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Feedback")
                } footer: {
                    Text("Open Cookbook is still a work in progress. We'd love to hear your suggestions and feedback.")
                }

                Section {
                    HStack {
                        Text("App Version")
                        Spacer()
                        Text(appVersion)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("About")
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog(
                "Change Folder?",
                isPresented: $showChangeConfirmation,
                titleVisibility: .visible
            ) {
                if showsiCloudFolderOption {
                    Button("Use Open Cookbook in iCloud Drive") {
                        Task { await useiCloudFolder() }
                    }
                }
                Button(showsiCloudFolderOption ? "Choose a Folder…" : "Change Folder") {
                    showFolderPicker = true
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Changing your folder will switch to a different recipe collection. Your current recipes will not be moved.")
            }
            .sheet(isPresented: $showFolderPicker) {
                FolderPicker(
                    selectedURL: $selectedURL,
                    initialDirectory: folderManager.selectedFolderURL,
                    onSelect: { url in
                        try? folderManager.saveFolder(url)
                        showFolderPicker = false
                    },
                    onCancel: {
                        showFolderPicker = false
                    }
                )
            }
            .alert("Turn On iCloud Drive", isPresented: $showiCloudOff) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(OnboardingView.iCloudOffMessage)
            }
            .alert(
                "Couldn't Use iCloud Drive",
                isPresented: Binding(get: { iCloudFolderError != nil }, set: { if !$0 { iCloudFolderError = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(iCloudFolderError ?? "")
            }
            .settingsRouteDestinations(keyStore: keyStore)
            .alert("Error Loading Samples", isPresented: $showSampleLoadError) {
                Button("OK", role: .cancel) {}
            } message: {
                if let error = sampleLoadError {
                    Text(error.localizedDescription)
                }
            }
            .alert("Samples Loaded", isPresented: $showSamplesSuccess) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("\(samplesLoadedCount) sample recipes were added to your folder.")
            }
        }
    }

    /// Offer the Open Cookbook iCloud folder unless its Recipes folder is already the folder.
    /// When iCloud is off, choosing it explains how to turn it on.
    private var showsiCloudFolderOption: Bool {
        let path = folderManager.selectedFolderURL?.path ?? ""
        return FolderManager.appContainerDisplayName(forPath: path) != "iCloud Drive › Open Cookbook › Recipes"
    }

    private func useiCloudFolder() async {
        do {
            try await folderManager.createDefaultiCloudFolder()
        } catch FolderError.iCloudUnavailable {
            showiCloudOff = true
        } catch {
            iCloudFolderError = (error as? FolderError)?.errorDescription ?? error.localizedDescription
        }
    }

    // MARK: - Subviews

    private var importRecipeSection: some View {
        Section {
            Picker("Provider", selection: $importProvider) {
                Text("Claude (Anthropic)").tag("claude")
            }

            if importProvider == "claude" {
                Picker("Model", selection: claudeModel) {
                    ForEach(AnthropicAPIService.ClaudeModel.allCases) { model in
                        Text(model.displayName).tag(model)
                    }
                }
                ClaudeKeysRow(keyStore: keyStore)
            }
        } header: {
            Text("Import Recipe")
        } footer: {
            Text("Open Cookbook uses Claude to import recipes from websites or images.")
        }
    }

    /// The stored model, read so that a model ID saved by an earlier build shows as its family.
    private var claudeModel: Binding<AnthropicAPIService.ClaudeModel> {
        Binding(
            get: { AnthropicAPIService.ClaudeModel(storedValue: claudeModelRawValue) },
            set: { claudeModelRawValue = $0.rawValue }
        )
    }

    // MARK: - Helper Methods

    private func loadSampleRecipes() {
        isLoadingSamples = true
        defer { isLoadingSamples = false }

        // Check if folder is selected
        guard let selectedFolder = folderManager.selectedFolderURL else {
            sampleLoadError = NSError(
                domain: "SettingsView",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Please select a recipe folder first before loading sample recipes."]
            )
            showSampleLoadError = true
            return
        }

        do {
            // Copy sample recipes (fast operation for 5 small files)
            let copiedFiles = try SampleRecipeLoader.copySampleRecipes(to: selectedFolder)
            samplesLoadedCount = copiedFiles.count
            showSamplesSuccess = true
        } catch {
            sampleLoadError = error
            showSampleLoadError = true
        }
    }
}

#Preview {
    SettingsView()
        .environment(FolderManager())
        .environment(SharedKeyCoordinator())
}
