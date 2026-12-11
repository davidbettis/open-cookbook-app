//
//  InvitationReadySheet.swift
//  OpenCookbook
//
//  Shown once an invitation exists, so the owner can send its link
//

import SwiftUI

struct InvitationReadySheet: View {
    @Environment(\.dismiss) private var dismiss
    let share: CreatedShareItem
    let recipient: String
    let onDone: () -> Void
    /// When the link stops working. The record's own date is set when it's saved, moments earlier.
    @State private var expiresAt = Date().addingTimeInterval(CloudKitKeySharing.invitationLifetime)
    @State private var showQRCode = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "paperplane.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)

                Text("Invitation Ready")
                    .font(.title2.bold())

                Text("Send the link to \(recipient) with Messages or Mail. It only works for their Apple Account, and stops working once they've added the key.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                ShareLink(
                    item: share.share.url,
                    subject: Text(InvitationMessage.subject),
                    message: Text(InvitationMessage.body)
                ) {
                    Label("Send Link…", systemImage: "paperplane")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    showQRCode = true
                } label: {
                    Label("Show QR Code", systemImage: "qrcode")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .padding()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onDone()
                        dismiss()
                    }
                }
            }
        }
        .sheet(isPresented: $showQRCode) {
            InvitationQRSheet(url: share.share.url, recipient: recipient, expiresAt: expiresAt)
        }
        .sharedKeyHost()
    }
}

/// The text sent with an invitation link, the first time and when it's sent again.
enum InvitationMessage {
    static let subject = "Recipe import in Open Cookbook"
    static let body = "I've shared recipe import in Open Cookbook with you. Open this link on your iPhone, iPad, or Mac with Open Cookbook installed. If it opens a web page instead, copy the link, then in Open Cookbook go to Settings → Claude Keys → Add Key → Open an Invitation."
}
