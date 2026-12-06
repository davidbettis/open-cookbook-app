//
//  ConfirmSharedKeyView.swift
//  OpenCookbook
//
//  Sheet where a recipient reviews and adds a key someone shared through iCloud
//

import SwiftUI

struct ConfirmSharedKeyView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SharedKeyCoordinator.self) private var coordinator
    @State private var viewModel: ConfirmSharedKeyViewModel
    @State private var confirmTask: Task<Void, Never>?

    init(share: IncomingShare) {
        self.init(viewModel: ConfirmSharedKeyViewModel(share: share))
    }

    init(viewModel: ConfirmSharedKeyViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)

                    Text(viewModel.headline)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)

                    SharedKeyDetails(viewModel: viewModel)

                    ConfirmSharedKeyActions(
                        viewModel: viewModel,
                        onConfirm: startConfirm,
                        onDone: { finish(useKey: true) },
                        onKeepCurrent: { finish(useKey: false) },
                        onClose: { dismiss() }
                    )
                }
                .padding()
            }
            .navigationTitle("Shared Key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if viewModel.state != .saved {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
        }
        // Once the key is saved, Done is the only way out.
        .interactiveDismissDisabled(viewModel.state == .verifying || viewModel.state == .saved)
        .task {
            viewModel.onKeyChanged = { [coordinator] in coordinator.keyDidChange() }
            await viewModel.load()
        }
        .onDisappear { confirmTask?.cancel() }
    }

    private func startConfirm() {
        confirmTask = Task { await viewModel.confirm() }
    }

    private func finish(useKey: Bool) {
        guard viewModel.state == .alreadyAdded else {
            dismiss()
            return
        }
        Task {
            if useKey {
                await viewModel.useExistingKey()
            } else {
                await viewModel.keepCurrentKey()
            }
            dismiss()
        }
    }
}

/// The masked key, who pays, and which key imports use now.
private struct SharedKeyDetails: View {
    let viewModel: ConfirmSharedKeyViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let maskedKey = viewModel.maskedKey {
                LabeledContent("Key") {
                    Text(maskedKey).monospaced()
                }
            }
            Text(viewModel.billingNote)
                .font(.callout)
                .foregroundStyle(.secondary)

            if let note = viewModel.selectionNote {
                Label(note, systemImage: "arrow.triangle.swap")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// The status line and buttons for each state of the confirmation.
private struct ConfirmSharedKeyActions: View {
    let viewModel: ConfirmSharedKeyViewModel
    let onConfirm: () -> Void
    let onDone: () -> Void
    let onKeepCurrent: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            switch viewModel.state {
            case .loading:
                ProgressView("Opening the invitation…").padding(.vertical, 8)
            case .review:
                primaryButton("Add Key", action: onConfirm)
            case .verifying:
                ProgressView("Checking the key…").padding(.vertical, 8)
            case .saved:
                Label("Recipe import is ready.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                primaryButton("Done", action: onDone)
            case .alreadyAdded where viewModel.isAlreadyInUse:
                Label("This key is already in your list, and imports use it.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                primaryButton("Done", action: onDone)
            case .alreadyAdded:
                Label("This key is already in your list.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                primaryButton("Use This Key", action: onDone)
                Button(action: onKeepCurrent) {
                    Text("Keep Current Key").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            case .failed(let message):
                Text(message).foregroundStyle(.red).multilineTextAlignment(.center)
                primaryButton("Try Again", action: onConfirm)
            case .unavailable(let message):
                Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
                primaryButton("Close", action: onClose)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

#if DEBUG
#Preview("New key") {
    ConfirmSharedKeyView(viewModel: ConfirmSharedKeyViewModel(
        share: IncomingShare(ownerName: "David Bettis"),
        store: ImportKeyStore.inMemory(),
        verifier: PreviewKeys.slowSuccess,
        sharing: FakeKeySharing(contents: PreviewKeys.contents())
    ))
    .environment(SharedKeyCoordinator())
}

#Preview("Replaces current, then fails") {
    ConfirmSharedKeyView(viewModel: ConfirmSharedKeyViewModel(
        share: IncomingShare(ownerName: "David Bettis"),
        store: ImportKeyStore.inMemory([(PreviewKeys.own, .own)]),
        verifier: PreviewKeys.revoked,
        sharing: FakeKeySharing(contents: PreviewKeys.contents())
    ))
    .environment(SharedKeyCoordinator())
}

#Preview("Expired") {
    ConfirmSharedKeyView(viewModel: ConfirmSharedKeyViewModel(
        share: IncomingShare(ownerName: nil),
        store: ImportKeyStore.inMemory(),
        sharing: FakeKeySharing(contents: PreviewKeys.contents(expiresAt: .distantPast))
    ))
    .environment(SharedKeyCoordinator())
}
#endif
