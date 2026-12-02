//
//  ShareImportKeyView.swift
//  OpenCookbook
//
//  Where a key owner turns a capped workspace key into a QR code to share
//

import SwiftUI

struct ShareImportKeyView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: ShareImportKeyViewModel

    init(viewModel: ShareImportKeyViewModel = ShareImportKeyViewModel()) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        Form {
            ShareKeySetupSection()
            ShareKeyInputSection(viewModel: viewModel)
            createSection
        }
        .navigationTitle("Share an Import Key")
        .sheet(item: codeBinding) { payload in
            if let image = viewModel.qrImage {
                ShareCodeSheet(viewModel: viewModel, payload: payload, image: image)
            }
        }
        .confirmationDialog(
            "Share a Key You Use?",
            isPresented: $viewModel.showOwnKeyConfirmation,
            titleVisibility: .visible
        ) {
            Button("Share Anyway", role: .destructive) {
                Task { await viewModel.confirmShareOwnKey() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This key is in your Claude Keys list. Anyone with the code can spend from it until you disable it. Create a separate workspace key with a spend limit instead.")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { viewModel.isCodeHidden = true }
        }
        .onDisappear { viewModel.clear() }
    }

    /// Shows the code sheet once a code is ready; closing it keeps the key for another code.
    private var codeBinding: Binding<SharedKeyPayload?> {
        Binding(
            get: { viewModel.readyPayload },
            set: { if $0 == nil { viewModel.dismissCode() } }
        )
    }

    private var createSection: some View {
        Section {
            Button {
                Task { await viewModel.createCode() }
            } label: {
                HStack {
                    Text("Verify & Create Code")
                    Spacer()
                    if viewModel.state == .verifying {
                        ProgressView()
                    }
                }
            }
            .disabled(!viewModel.canCreate)

            if case .failed(let message) = viewModel.state {
                Label(message, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red)
            }
        }
    }
}

/// The steps for making a capped workspace key, and the warning about main keys.
private struct ShareKeySetupSection: View {
    // Force unwrap is safe: a fixed, valid URL literal.
    private static let consoleURL = URL(string: "https://platform.claude.com")!

    var body: some View {
        Section {
            Text("1. In the Claude Console, create a workspace for this person.")
            Text("2. Set a monthly spend limit on it.")
            Text("3. Create an API key in that workspace and paste it below.")
            Link("Open the Claude Console", destination: Self.consoleURL)
            Label(
                "Never share your main key. Anyone with this code can use it until you disable it in the Console. The limit can take about a minute to stop requests.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.callout)
            .foregroundStyle(.orange)
        } header: {
            Text("Before You Share")
        }
    }
}

/// The key to share and the owner's name.
private struct ShareKeyInputSection: View {
    @Bindable var viewModel: ShareImportKeyViewModel
    @State private var showKey = false

    var body: some View {
        Section {
            HStack {
                // No .password content type: iOS shouldn't offer to save this key.
                Group {
                    if showKey {
                        TextField("Workspace API Key", text: $viewModel.keyInput)
                    } else {
                        SecureField("Workspace API Key", text: $viewModel.keyInput)
                    }
                }
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

                Button {
                    showKey.toggle()
                } label: {
                    Image(systemName: showKey ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showKey ? "Hide key" : "Show key")
            }

            TextField("Your Name (optional)", text: $viewModel.fromName)
                .textContentType(.name)
        } header: {
            Text("Key to Share")
        } footer: {
            if let error = viewModel.keyFormatError {
                Text(error).foregroundStyle(.red)
            } else {
                Text("Your name is shown to the person you share with.")
            }
        }
    }
}

/// Presents the finished code on its own, so it's the first thing the owner sees.
private struct ShareCodeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: ShareImportKeyViewModel
    let payload: SharedKeyPayload
    let image: UIImage

    var body: some View {
        NavigationStack {
            ScrollView {
                ShareCodeCard(viewModel: viewModel, payload: payload, image: image)
                    .padding()
            }
            .navigationTitle("Share Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .toast(isPresented: $viewModel.didCopyLink, message: "Link copied")
        .sharedKeyHost()
    }
}

/// The finished QR code with its details and sharing actions.
private struct ShareCodeCard: View {
    @Bindable var viewModel: ShareImportKeyViewModel
    let payload: SharedKeyPayload
    let image: UIImage

    var body: some View {
        VStack(spacing: 16) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 320)
                .blur(radius: viewModel.isCodeHidden ? 24 : 0)
                .overlay {
                    if viewModel.isCodeHidden {
                        Button("Tap to Show Code") { viewModel.isCodeHidden = false }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .accessibilityLabel("QR code for sharing your import key")

            VStack(spacing: 4) {
                if let from = payload.from {
                    Text("From: \(from)")
                }
                Text(payload.maskedKey)
                    .monospaced()
                    .foregroundStyle(.secondary)
            }

            Text("Share this privately, e.g. in person or a direct message.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack {
                ShareLink(
                    item: Image(uiImage: image),
                    preview: SharePreview("Open Cookbook import key", image: Image(uiImage: image))
                ) {
                    Label("Share…", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)

                Button {
                    viewModel.copyLink()
                } label: {
                    Label("Copy Link", systemImage: "link")
                }
                .buttonStyle(.bordered)
            }
            .disabled(viewModel.isCodeHidden)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        ShareImportKeyView(viewModel: ShareImportKeyViewModel(
            store: ImportKeyStore.inMemory([(PreviewKeys.own, .own)]),
            verifier: PreviewKeys.slowSuccess
        ))
    }
}
#endif
