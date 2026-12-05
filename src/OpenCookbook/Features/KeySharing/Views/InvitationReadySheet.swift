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
                    subject: Text("Recipe import in Open Cookbook"),
                    message: Text("I've shared recipe import in Open Cookbook with you. Open this link on your iPhone, iPad, or Mac with Open Cookbook installed. If it opens a web page instead, copy the link, then in Open Cookbook go to Settings → Claude Keys → Add Key → Open an Invitation.")
                ) {
                    Label("Send Link…", systemImage: "paperplane")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Text("You'll see when they've added it under Shared by You in Claude Keys.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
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
        .sharedKeyHost()
    }
}
