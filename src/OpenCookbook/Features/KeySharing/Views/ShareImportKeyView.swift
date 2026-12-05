//
//  ShareImportKeyView.swift
//  OpenCookbook
//
//  Where a key owner sends a capped workspace key to one person through iCloud
//

import SwiftUI

struct ShareImportKeyView: View {
    @Environment(\.dismiss) private var dismiss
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
        // Once the invitation sheet closes, the workflow is done: go back to Settings,
        // where Shared With lists the new invitation.
        .sheet(item: readyBinding, onDismiss: { dismiss() }) { share in
            InvitationReadySheet(share: share, recipient: viewModel.recipientInput) {
                viewModel.startOver()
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
            Text("This key is in your Claude Keys list. Create a separate workspace key with a spending limit for this person instead.")
        }
        .task { await viewModel.checkAccount() }
        .onDisappear { viewModel.clear() }
    }

    private var readyBinding: Binding<CreatedShareItem?> {
        Binding(
            get: { viewModel.readyShare.map(CreatedShareItem.init) },
            set: { if $0 == nil { viewModel.startOver() } }
        )
    }

    private var createSection: some View {
        Section {
            Button {
                Task { await viewModel.createInvitation() }
            } label: {
                HStack {
                    Text("Check Key & Create Invitation")
                    Spacer()
                    if viewModel.state == .working {
                        ProgressView()
                    }
                }
            }
            .disabled(!viewModel.canCreate)

            if case .failed(let message) = viewModel.state {
                Label(message, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.red)
            }
            if viewModel.isAccountAvailable == false {
                Label("Sign in to iCloud in Settings to share a key.", systemImage: "icloud.slash")
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("The invitation is sent through iCloud and only works for the person you enter. Their Open Cookbook uses this key for imports, billed to you.")
        }
    }
}

/// Lets `.sheet(item:)` present a created invitation.
struct CreatedShareItem: Identifiable {
    let share: CreatedShare
    var id: String { share.recordName }
}

/// The setup the owner does in the Claude Console first.
private struct ShareKeySetupSection: View {
    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("In the Claude Console at platform.claude.com:")
                ForEach(Array(ShareImportKeyViewModel.setupSteps.enumerated()), id: \.offset) { index, step in
                    Text("\(index + 1). \(step)")
                }
            }
        } header: {
            Text("Before You Share")
        } footer: {
            Text("Never share your main key. A separate workspace with a spending limit caps what this person can spend, and you can turn it off in the Console at any time.")
        }
    }
}

/// Who to send to, and the key to send.
private struct ShareKeyInputSection: View {
    @Bindable var viewModel: ShareImportKeyViewModel

    var body: some View {
        Section {
            TextField("Their email or phone number", text: $viewModel.recipientInput)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            // No .password content type: iOS shouldn't offer to save this key.
            SecureField("Workspace API Key", text: $viewModel.keyInput)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        } header: {
            Text("Send To")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let error = viewModel.recipientError ?? viewModel.keyFormatError {
                    Text(error).foregroundStyle(.red)
                } else {
                    Text("Use the email or phone number they use with Apple.")
                }
                if let previous = viewModel.duplicateRecipient {
                    Text("You already shared this key with \(previous). Give each person their own workspace so you can turn them off separately.")
                        .foregroundStyle(.orange)
                }
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        ShareImportKeyView(viewModel: ShareImportKeyViewModel(
            store: ImportKeyStore.inMemory([(PreviewKeys.own, .own)]),
            verifier: PreviewKeys.slowSuccess,
            sharing: FakeKeySharing(),
            log: KeyShareLog(defaults: InMemoryDefaults())
        ))
    }
}
#endif
