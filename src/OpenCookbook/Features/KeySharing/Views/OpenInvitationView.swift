//
//  OpenInvitationView.swift
//  OpenCookbook
//
//  Where a recipient pastes an invitation link that opened a web page
//  instead of the app
//

import SwiftUI

struct OpenInvitationView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: OpenInvitationViewModel

    init(viewModel: OpenInvitationViewModel = OpenInvitationViewModel()) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        Form {
            Section {
                TextField("https://www.icloud.com/share/…", text: $viewModel.linkInput, axis: .vertical)
                    .lineLimit(1...4)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                PasteButton(payloadType: String.self) { strings in
                    Task { @MainActor in
                        viewModel.linkInput = strings.first ?? ""
                    }
                }
            } header: {
                Text("Invitation Link")
            } footer: {
                if let error = viewModel.linkError {
                    Text(error).foregroundStyle(.red)
                } else {
                    Text("If tapping an invitation opened a web page instead of Open Cookbook, copy the link from the message and paste it here.")
                }
            }

            Section {
                Button {
                    Task { await viewModel.open() }
                } label: {
                    HStack {
                        Text("Open Invitation")
                        Spacer()
                        if viewModel.state == .opening {
                            ProgressView()
                        }
                    }
                }
                .disabled(!viewModel.canOpen)

                if case .failed(let message) = viewModel.state {
                    Label(message, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Open an Invitation")
        // When the invitation sheet closes, go back to Claude Keys, where the key list shows the result.
        .sheet(item: $viewModel.openedShare, onDismiss: { dismiss() }) { share in
            ConfirmSharedKeyView(share: share)
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        OpenInvitationView(viewModel: OpenInvitationViewModel(sharing: FakeKeySharing(contents: PreviewKeys.contents())))
    }
    .environment(SharedKeyCoordinator())
}
#endif
