//
//  CloudKitSpikeView.swift
//  OpenCookbook
//
//  DEBUG-only screens for checking CloudKit key sharing on real devices
//  (Phase 0 of docs/specs/share-import-key-cloudkit.md). They share a dummy
//  secret, never a real key, and are removed once the real screens exist.
//

#if DEBUG
import CloudKit
import os.log
import SwiftUI

private let logger = Logger(subsystem: "com.opencookbook", category: "KeySharingSpike")

/// A share sheet item that creates the CloudKit share when the person picks how to send it.
struct SpikeShareItem: Transferable {
    let secret: String
    let from: String?

    static var transferRepresentation: some TransferRepresentation {
        CKShareTransferRepresentation { item in
            .prepareShare(
                container: CKContainer(identifier: CloudKitKeySharing.containerID),
                allowedSharingOptions: CloudKitKeySharing.allowedSharingOptions
            ) {
                try await CloudKitKeySharing().createShare(key: item.secret, from: item.from)
            }
        }
    }
}

/// Owner side: sends a dummy secret to one person.
struct CloudKitSpikeView: View {
    @State private var accountStatus = "Checking…"
    @State private var secret = "spike-" + String(UUID().uuidString.prefix(8))
    @State private var fromName = "Spike Tester"
    @State private var cleanupMessage: String?

    private let sharing = CloudKitKeySharing()

    var body: some View {
        Form {
            Section("iCloud") {
                LabeledContent("Account", value: accountStatus)
                LabeledContent("Mac", value: ProcessInfo.processInfo.isiOSAppOnMac ? "Yes" : "No")
            }

            Section {
                TextField("Dummy secret", text: $secret)
                    .font(.body.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                TextField("From", text: $fromName)
                ShareLink(
                    item: SpikeShareItem(secret: secret, from: fromName.isEmpty ? nil : fromName),
                    preview: SharePreview(fromName.isEmpty ? "Recipe import" : "Recipe import from \(fromName)")
                ) {
                    Label("Share Test Invitation…", systemImage: "person.crop.circle.badge.plus")
                }
            } header: {
                Text("Send")
            } footer: {
                Text("Send it through Messages to a different Apple Account. Check: the sheet only offers \"Only invited people\", and a forwarded link fails for anyone else.")
            }

            Section {
                Button("Delete All My Test Invitations", role: .destructive) {
                    Task {
                        do {
                            try await sharing.deleteAllOutgoing()
                            cleanupMessage = "Deleted."
                        } catch {
                            cleanupMessage = error.localizedDescription
                        }
                    }
                }
                if let cleanupMessage {
                    Text(cleanupMessage).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("CloudKit Sharing Test")
        .task {
            let status = try? await CKContainer(identifier: CloudKitKeySharing.containerID).accountStatus()
            accountStatus = switch status {
            case .available: "Available"
            case .noAccount: "Not signed in"
            case .restricted: "Restricted"
            case .temporarilyUnavailable: "Temporarily unavailable"
            default: "Unknown"
            }
        }
    }
}

/// Recipient side: shows what arrives, before and after accepting.
struct CloudKitSpikeReceiveView: View {
    @Environment(\.dismiss) private var dismiss
    let share: IncomingShare

    @State private var preview = "Checking…"
    @State private var received: String?
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var leftShare = false

    private let sharing = CloudKitKeySharing()

    var body: some View {
        NavigationStack {
            Form {
                Section("Invitation") {
                    LabeledContent("Owner (iCloud)", value: share.ownerName ?? "–")
                    LabeledContent("Title", value: share.title ?? "–")
                    LabeledContent("Before accepting", value: preview)
                }

                Section("Accept") {
                    Button("Accept and Read Secret") {
                        Task { await accept() }
                    }
                    .disabled(isWorking || received != nil)

                    if isWorking { ProgressView() }
                    if let received {
                        Text(received).font(.caption.monospaced())
                    }
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }

                if received != nil {
                    Section {
                        Button(leftShare ? "Left the Share" : "Leave Share") {
                            Task {
                                await sharing.leave(share)
                                leftShare = true
                            }
                        }
                        .disabled(leftShare)
                    } footer: {
                        Text("After leaving, the owner's record stays in their iCloud; opening the link again should say it isn't available.")
                    }
                }
            }
            .navigationTitle("Test Invitation")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task {
                if let contents = await sharing.previewBeforeAccepting(share) {
                    preview = "Readable (\(contents.key.count) characters)"
                } else {
                    preview = "Not readable"
                }
                logger.info("Preview before accepting: \(preview, privacy: .public)")
            }
        }
    }

    private func accept() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let contents = try await sharing.receive(share)
            let expires = contents.expiresAt?.formatted(date: .abbreviated, time: .shortened) ?? "–"
            received = "secret: \(contents.key)\nfrom: \(contents.from ?? "–")\nversion: \(contents.version), provider: \(contents.provider)\nexpires: \(expires)"
            logger.info("Accepted and read the test invitation")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
#endif
