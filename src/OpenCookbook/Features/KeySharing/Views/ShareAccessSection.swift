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
    @State private var entryForQRCode: KeyShareLogEntry?

    init(viewModel: ShareAccessViewModel = ShareAccessViewModel()) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        Section {
            ForEach(viewModel.entries) { entry in
                KeyShareRow(entry: entry, onShowQRCode: { entryForQRCode = entry })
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
                        if entry.status == .waiting, let url = entry.shareURL {
                            ShareLink(
                                item: url,
                                subject: Text(InvitationMessage.subject),
                                message: Text(InvitationMessage.body)
                            ) {
                                Label("Send Link Again…", systemImage: "square.and.arrow.up")
                            }
                            Button("Show QR Code", systemImage: "qrcode") { entryForQRCode = entry }
                        }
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
            .sheet(item: $entryForQRCode) { entry in
                if let url = entry.shareURL {
                    InvitationQRSheet(url: url, recipient: entry.displayName, expiresAt: entry.expiresAt)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await viewModel.refresh() } }
            }
        } header: {
            Text("Shared by You")
        } footer: {
            Text(viewModel.hasReceived
                ? "To turn off someone's access, disable their key in the Claude Console."
                : "Let friends or family import recipes with your Claude key, without their own account. Their imports are billed to you.")
        }
    }
}

/// One invitation: who it's for, which key, and where it stands. A waiting
/// invitation can be sent again or shown as a QR code.
private struct KeyShareRow: View {
    let entry: KeyShareLogEntry
    let onShowQRCode: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayName)
                Text(entry.maskedKey)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text(Self.statusText(for: entry))
                    .font(.caption)
                    .foregroundStyle(entry.status == .received ? .green : .secondary)
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: 0)

            if entry.status == .waiting, let url = entry.shareURL {
                ShareLink(
                    item: url,
                    subject: Text(InvitationMessage.subject),
                    message: Text(InvitationMessage.body)
                ) {
                    Label("Send Link Again to \(entry.displayName)", systemImage: "square.and.arrow.up")
                }
                Button(action: onShowQRCode) {
                    Label("Show QR Code for \(entry.displayName)", systemImage: "qrcode")
                }
            }
        }
        .labelStyle(.iconOnly)
        .imageScale(.large)
        // Separate tap targets, rather than the whole row acting as one button.
        .buttonStyle(.borderless)
    }

    static func statusText(for entry: KeyShareLogEntry) -> String {
        switch entry.status {
        case .waiting:
            return "Waiting · expires \(entry.expiresAt.formatted(date: .abbreviated, time: .shortened))"
        case .received:
            return "Received · sent \(entry.createdAt.formatted(date: .abbreviated, time: .omitted))"
        case .expired:
            return "Expired \(entry.expiresAt.formatted(date: .abbreviated, time: .omitted))"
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
