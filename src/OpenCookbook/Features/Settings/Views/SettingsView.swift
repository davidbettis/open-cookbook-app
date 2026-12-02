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
    @AppStorage("claudeModel") private var claudeModelRawValue: String = AnthropicAPIService.ClaudeModel.sonnet.rawValue
    private let keyStore: any ImportKeyStoring = ImportKeyStore()
    @State private var showFolderPicker = false
    @State private var showChangeConfirmation = false
    @State private var selectedURL: URL?
    @State private var isLoadingSamples = false
    @State private var showSampleLoadError = false
    @State private var sampleLoadError: Error?
    @State private var samplesLoadedCount = 0
    @State private var showSamplesSuccess = false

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
                    Text("Instructions may not be numbered. Turn on to add numbering to all recipes.")
                }

                Section {
                    Picker("Amount Format", selection: $amountDisplayFormat) {
                        Text("Original").tag(AmountDisplayFormat.original.rawValue)
                        Text("Decimal").tag(AmountDisplayFormat.decimal.rawValue)
                        Text("Fraction").tag(AmountDisplayFormat.fraction.rawValue)
                    }
                } footer: {
                    Text("Choose how ingredient amounts are displayed. Original shows amounts as written in the recipe file.")
                }

                importRecipeSection

                if importProvider == "claude" {
                    ImportKeysSection(keyStore: keyStore)
                    #if DEBUG
                    Section("Debug") {
                        NavigationLink("CloudKit Sharing Test", value: SettingsRoute.cloudKitSpike)
                    }
                    #endif
                }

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
                    Text("Add 5 sample recipes in RecipeMD format to your selected folder for testing.")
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
                Button("Change Folder", role: .destructive) {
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
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .addOwnKey:
                    AddOwnKeyView()
                #if DEBUG
                case .cloudKitSpike:
                    CloudKitSpikeView()
                #endif
                }
            }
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

    // MARK: - Subviews

    private var importRecipeSection: some View {
        Section {
            Picker("Provider", selection: $importProvider) {
                Text("Claude (Anthropic)").tag("claude")
            }

            if importProvider == "claude" {
                Picker("Model", selection: $claudeModelRawValue) {
                    ForEach(AnthropicAPIService.ClaudeModel.allCases) { model in
                        Text(model.displayName).tag(model.rawValue)
                    }
                }
            }
        } header: {
            Text("Import Recipe")
        } footer: {
            Text("Open Cookbook uses Claude to import recipes from websites or images.")
        }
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
