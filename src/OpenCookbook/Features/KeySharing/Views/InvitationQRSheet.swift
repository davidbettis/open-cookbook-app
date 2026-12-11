//
//  InvitationQRSheet.swift
//  OpenCookbook
//
//  Shows an invitation link as a QR code, for handing it over in person
//

import SwiftUI

struct InvitationQRSheet: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    let recipient: String
    let expiresAt: Date

    /// Drawn once; the link doesn't change while the sheet is open.
    @State private var image: UIImage?
    @State private var didRender = false
    @State private var saveState: SaveState = .idle

    enum SaveState: Equatable {
        case idle, saving, saved
        case failed(PhotoLibrarySaver.SaveError)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let image {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 320)
                            // Black on white in Dark Mode too, so cameras can read it.
                            .padding(12)
                            .background(.white, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel("QR code for the invitation to \(recipient)")
                    } else if didRender {
                        Label("Couldn't create the QR code. Send the link instead.", systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                    }

                    Text("Expires: \(expiresAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if case .failed(let error) = saveState {
                        VStack(spacing: 4) {
                            Text(error.errorDescription ?? "")
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                            if error == .accessDenied, let settings = URL(string: UIApplication.openSettingsURLString) {
                                Link("Open Settings", destination: settings)
                            }
                        }
                        .font(.footnote)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                if let image {
                    ToolbarItem(placement: .primaryAction) {
                        saveButton(qrImage: image)
                    }
                }
            }
            .task {
                image = QRCodeService.makeImage(from: url.absoluteString)
                didRender = true
            }
        }
    }

    /// Saves the code, with instructions and its expiry date, as a photo.
    @ViewBuilder
    private func saveButton(qrImage: UIImage) -> some View {
        switch saveState {
        case .saving:
            ProgressView()
        case .saved:
            Image(systemName: "checkmark")
                .accessibilityLabel("Saved to Photos")
        case .idle, .failed:
            Button {
                Task { await save(qrImage: qrImage) }
            } label: {
                Label("Save to Photos", systemImage: "square.and.arrow.down")
                    .labelStyle(.iconOnly)
            }
        }
    }

    private func save(qrImage: UIImage) async {
        guard let card = InvitationCard.render(qrImage: qrImage, expiresAt: expiresAt) else {
            saveState = .failed(.failed)
            return
        }
        saveState = .saving
        do {
            try await PhotoLibrarySaver.save(card)
            saveState = .saved
        } catch {
            saveState = .failed(error)
        }
    }
}

#Preview {
    InvitationQRSheet(
        url: URL(string: "https://www.icloud.com/share/0aBcDeFgHiJkLmNoPqRsTuVwX#Recipe_import")!,
        recipient: "sam@example.com",
        expiresAt: Date().addingTimeInterval(7 * 24 * 60 * 60)
    )
}
