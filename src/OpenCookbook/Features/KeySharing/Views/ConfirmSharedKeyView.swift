//
//  ConfirmSharedKeyView.swift
//  OpenCookbook
//
//  Sheet where a recipient reviews and approves a shared import key
//

import SwiftUI

struct ConfirmSharedKeyView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SharedKeyCoordinator.self) private var coordinator
    @State private var viewModel: ConfirmSharedKeyViewModel
    @State private var confirmTask: Task<Void, Never>?

    /// Called when the person taps Done after the key was saved or was already set up.
    private let onFinished: () -> Void

    init(payload: SharedKeyPayload, onFinished: @escaping () -> Void = {}) {
        self.init(viewModel: ConfirmSharedKeyViewModel(payload: payload), onFinished: onFinished)
    }

    init(viewModel: ConfirmSharedKeyViewModel, onFinished: @escaping () -> Void = {}) {
        _viewModel = State(initialValue: viewModel)
        self.onFinished = onFinished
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

                    keyDetails

                    ConfirmSharedKeyActions(
                        viewModel: viewModel,
                        onConfirm: startConfirm,
                        onDone: finish
                    )
                }
                .padding()
            }
            .navigationTitle("Shared Key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !mustFinishWithDone {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
        }
        .interactiveDismissDisabled(viewModel.isVerifying || mustFinishWithDone)
        .onAppear {
            viewModel.onKeyChanged = { [coordinator] in coordinator.keyDidChange() }
        }
        .onDisappear { confirmTask?.cancel() }
    }

    private var keyDetails: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Key") {
                Text(viewModel.payload.maskedKey)
                    .monospaced()
            }
            Text("Imports will be billed to the person who shared this key. They can turn it off at any time.")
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

    /// Once the key is saved or found already set up, Done is the only way out,
    /// so `finish()` always runs (it updates the "shared by" record and tells the
    /// presenter the flow is over).
    private var mustFinishWithDone: Bool {
        viewModel.state == .saved || viewModel.state == .alreadyAdded
    }

    private func startConfirm() {
        confirmTask = Task { await viewModel.confirm() }
    }

    private func finish() {
        viewModel.finishAlreadyAdded()
        onFinished()
        dismiss()
    }
}

/// The status line and primary button for each state of the confirmation.
private struct ConfirmSharedKeyActions: View {
    let viewModel: ConfirmSharedKeyViewModel
    let onConfirm: () -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            switch viewModel.state {
            case .review:
                primaryButton(viewModel.confirmTitle, action: onConfirm)
            case .verifying:
                ProgressView("Checking the key…")
                    .padding(.vertical, 8)
            case .saved:
                Label("Recipe import is ready.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                primaryButton("Done", action: onDone)
            case .alreadyAdded:
                Label("This key is already in your list. Imports will use it.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                primaryButton("Done", action: onDone)
            case .failed(let message):
                Text(message)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                primaryButton("Try Again", action: onConfirm)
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
        payload: PreviewKeys.payload(),
        store: ImportKeyStore.inMemory(),
        verifier: PreviewKeys.slowSuccess
    ))
    .environment(SharedKeyCoordinator())
}

#Preview("Replace, then fail") {
    ConfirmSharedKeyView(viewModel: ConfirmSharedKeyViewModel(
        payload: PreviewKeys.payload(),
        store: ImportKeyStore.inMemory([(PreviewKeys.own, .own)]),
        verifier: PreviewKeys.revoked
    ))
    .environment(SharedKeyCoordinator())
}

#Preview("No name") {
    ConfirmSharedKeyView(viewModel: ConfirmSharedKeyViewModel(
        payload: PreviewKeys.payload(from: nil),
        store: ImportKeyStore.inMemory(),
        verifier: PreviewKeys.slowSuccess
    ))
    .environment(SharedKeyCoordinator())
}

#Preview("Already set up") {
    ConfirmSharedKeyView(viewModel: ConfirmSharedKeyViewModel(
        payload: PreviewKeys.payload(),
        store: ImportKeyStore.inMemory([(PreviewKeys.shared, .shared(from: "David"))])
    ))
    .environment(SharedKeyCoordinator())
}
#endif
