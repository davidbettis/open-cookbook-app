//
//  AddOwnKeyView.swift
//  OpenCookbook
//
//  Where the person adds a Claude key of their own
//

import SwiftUI

struct AddOwnKeyView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SharedKeyCoordinator.self) private var coordinator
    @State private var viewModel: AddOwnKeyViewModel
    @State private var addTask: Task<Void, Never>?

    init(viewModel: AddOwnKeyViewModel = AddOwnKeyViewModel()) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        Form {
            Section {
                SecureField("sk-ant-…", text: $viewModel.keyInput)
                    .textContentType(.password)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit(startAdd)
                    .accessibilityLabel("API Key")

                if let message = viewModel.formatMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("API Key")
            } footer: {
                Text("Get a key at [platform.claude.com/settings/keys](https://platform.claude.com/settings/keys). It's checked with Anthropic before it's saved, and kept in iCloud Keychain so your other devices have it too.")
            }

            Section {
                Button(action: startAdd) {
                    HStack {
                        Text("Add Key")
                        Spacer()
                        if viewModel.isVerifying {
                            ProgressView()
                        }
                    }
                }
                .disabled(!viewModel.canAdd)

                if case .failed(let message) = viewModel.state {
                    Label(message, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Add My Key")
        .onAppear {
            viewModel.onKeyChanged = { [coordinator] in coordinator.keyDidChange() }
        }
        .onDisappear { addTask?.cancel() }
        .onChange(of: viewModel.state) { _, state in
            if state == .added { dismiss() }
        }
    }

    private func startAdd() {
        // Return can be pressed again during a check; keep the running task so
        // leaving the screen cancels the check that's actually in progress.
        guard viewModel.canAdd else { return }
        addTask?.cancel()
        addTask = Task { await viewModel.add() }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        AddOwnKeyView(viewModel: AddOwnKeyViewModel(
            store: ImportKeyStore.inMemory(),
            verifier: PreviewKeys.slowSuccess
        ))
    }
    .environment(SharedKeyCoordinator())
}
#endif
