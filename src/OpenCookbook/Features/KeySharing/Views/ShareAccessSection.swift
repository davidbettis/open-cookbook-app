//
//  ShareAccessSection.swift
//  OpenCookbook
//
//  The owner's entry point for sharing a key, and who they've shared with
//

import SwiftUI

struct ShareAccessSection: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: ShareAccessViewModel
    @State private var entryToCancel: KeyShareLogEntry?

    init(viewModel: ShareAccessViewModel = ShareAccessViewModel()) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        Section {
            ForEach(viewModel.entries) { entry in
                KeyShareRow(entry: entry)
                    // Not role: .destructive, which removes the row before the action runs.
                    .swipeActions {
                        if entry.status == .waiting {
                            Button("Cancel") { entryToCancel = entry }.tint(.red)
                        } else {
                            Button("Remove") { viewModel.remove(entry) }.tint(.gray)
                        }
                    }
                    // Right-click on Mac, long-press on iPhone and iPad.
                    .contextMenu {
                        if entry.status == .waiting {
                            Button("Cancel Invitation", systemImage: "xmark.circle", role: .destructive) {
                                entryToCancel = entry
                            }
                        } else {
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                viewModel.remove(entry)
                            }
                        }
                    }
                    .confirmationDialog(
                        "Cancel the invitation to \(entry.displayName)?",
                        isPresented: Binding(
                            get: { entryToCancel?.id == entry.id },
                            set: { if !$0 { entryToCancel = nil } }
                        ),
                        titleVisibility: .visible
                    ) {
                        Button("Cancel Invitation", role: .destructive) {
                            Task { await viewModel.cancel(entry) }
                        }
                        Button("Keep", role: .cancel) {}
                    } message: {
                        Text("The link will stop working.")
                    }
            }

            if let message = viewModel.errorMessage {
                Text(message).foregroundStyle(.red)
            }

            // Hooks sit on this row, which is always present: modifiers on a
            // Section apply to every row in it.
            NavigationLink(value: SettingsRoute.shareImportKey) {
                Label("Share a Key…", systemImage: "person.crop.circle.badge.plus")
            }
            .task { await viewModel.refresh() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await viewModel.refresh() } }
            }
        } header: {
            Text("Shared by You")
        } footer: {
            Text(viewModel.hasReceived
                ? "To turn off someone's access, disable their key in the Claude Console."
                : "Share a Claude key with friends or family. They can quickly import recipes using websites or photos. Spare them the complexity of getting a Claude account and key. You are financially responsible for keys from your account.")
        }
    }
}

/// One invitation: who it's for, which key, and where it stands.
private struct KeyShareRow: View {
    let entry: KeyShareLogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.displayName)
            Text(entry.maskedKey)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            Text(statusText)
                .font(.caption)
                .foregroundStyle(entry.status == .received ? .green : .secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var statusText: String {
        let date = entry.createdAt.formatted(date: .abbreviated, time: .omitted)
        switch entry.status {
        case .waiting: return "Waiting · sent \(date)"
        case .received: return "Received · sent \(date)"
        case .expired: return "Expired · sent \(date)"
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        Form {
            ShareAccessSection(viewModel: ShareAccessViewModel(
                sharing: FakeKeySharing(),
                log: KeyShareLog(defaults: InMemoryDefaults())
            ))
        }
    }
}
#endif
