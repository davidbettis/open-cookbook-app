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
    @State private var recipient = ""
    @State private var invitationURL: URL?
    @State private var inviteMessage: String?
    @State private var isInviting = false
    @State private var outgoing: [OutgoingShare] = []
    @State private var outgoingError: String?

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
                TextField("Recipient's email or phone", text: $recipient)
                    .keyboardType(.emailAddress)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Create Invitation for This Person") {
                    Task { await invite() }
                }
                .disabled(isInviting || CloudKitKeySharing.lookupInfo(for: recipient) == nil)
                if isInviting { ProgressView() }
                if let inviteMessage {
                    Text(inviteMessage).foregroundStyle(.secondary)
                }
                if let invitationURL {
                    ShareLink(item: invitationURL, message: Text("Open this on your iPhone, iPad or Mac to set up recipe import in Open Cookbook.")) {
                        Label("Send Link…", systemImage: "paperplane")
                    }
                }
            } header: {
                Text("Send to One Person (app adds them)")
            } footer: {
                Text("The app adds the person before sending, so the link only works for their Apple Account, whatever app you send it with. Forward it to another account to check.")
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
                Text("Send with Apple's Sheet (for comparison)")
            } footer: {
                Text("Send it through Messages to a different Apple Account. Check: the sheet only offers \"Only invited people\", and a forwarded link fails for anyone else.")
            }

            Section {
                ForEach(outgoing) { share in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(share.title)
                        Text(share.created?.formatted(date: .abbreviated, time: .shortened) ?? "–")
                            .font(.caption).foregroundStyle(.secondary)
                        if share.invitees.isEmpty {
                            Text("No one invited").font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(share.invitees, id: \.self) { invitee in
                            Text("\(invitee.name): \(invitee.status)").font(.caption)
                        }
                    }
                }
                if let outgoingError {
                    Text(outgoingError).foregroundStyle(.red)
                }
                Button("Refresh") { Task { await loadOutgoing() } }
            } header: {
                Text("My Invitations")
            } footer: {
                Text("Shows what the owner's app can see: who is invited and whether they accepted or left.")
            }

            Section {
                Button("Delete All My Test Invitations", role: .destructive) {
                    Task {
                        do {
                            try await sharing.deleteAllOutgoing()
                            cleanupMessage = "Deleted."
                            await loadOutgoing()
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
            await loadOutgoing()
        }
    }

    private func invite() async {
        guard let lookup = CloudKitKeySharing.lookupInfo(for: recipient) else { return }
        isInviting = true
        defer { isInviting = false }
        invitationURL = nil
        do {
            invitationURL = try await sharing.createShare(
                key: secret,
                from: fromName.isEmpty ? nil : fromName,
                inviting: lookup
            )
            inviteMessage = "Invitation ready. Send the link with any app."
            await loadOutgoing()
        } catch {
            inviteMessage = error.localizedDescription
        }
    }

    private func loadOutgoing() async {
        do {
            outgoing = try await sharing.outgoingShares()
            outgoingError = nil
        } catch {
            outgoingError = error.localizedDescription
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
    @State private var leaveResult: String?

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
                        Button("Leave Share") {
                            Task {
                                if let error = await sharing.leave(share) {
                                    leaveResult = "Couldn't leave: \(error.localizedDescription)"
                                } else {
                                    leaveResult = "Left the share."
                                }
                            }
                        }
                        .disabled(leaveResult != nil)
                        if let leaveResult {
                            Text(leaveResult).foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text("Leaving undoes accepting. You stay invited, so the same link works again until the owner deletes the invitation. Check the owner's My Invitations list to see your status after leaving.")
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
