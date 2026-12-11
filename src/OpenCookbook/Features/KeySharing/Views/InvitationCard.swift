//
//  InvitationCard.swift
//  OpenCookbook
//
//  An invitation's QR code with instructions, as an image to save or print.
//  It names no one: the image can end up anywhere.
//

import SwiftUI

struct InvitationCard: View {
    let qrImage: UIImage
    let expiresAt: Date

    var body: some View {
        VStack(spacing: 16) {
            Text("Open Cookbook")
                .font(.title.bold())
            Text("Recipe import, ready to add")
                .font(.title3)

            Image(uiImage: qrImage)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: 320, height: 320)

            VStack(alignment: .leading, spacing: 6) {
                Text("1. Install Open Cookbook from the App Store.")
                Text("2. Scan this code with your iPhone camera.")
            }
            .font(.body)

            Text("Expires: \(expiresAt.formatted(date: .long, time: .shortened))")
                .font(.callout)
                .foregroundStyle(.gray)
        }
        .padding(32)
        .frame(width: 440)
        // Always black on white, whatever the device's appearance.
        .foregroundStyle(.black)
        .background(.white)
        .environment(\.colorScheme, .light)
    }

    /// The card as an image, sharp enough to print.
    @MainActor
    static func render(qrImage: UIImage, expiresAt: Date) -> UIImage? {
        let renderer = ImageRenderer(content: InvitationCard(qrImage: qrImage, expiresAt: expiresAt))
        renderer.scale = 3
        return renderer.uiImage
    }
}

#Preview {
    if let code = QRCodeService.makeImage(from: "https://www.icloud.com/share/0aBcDeFgHiJkLmNoPqRsTuVwX#Recipe_import") {
        InvitationCard(qrImage: code, expiresAt: Date().addingTimeInterval(7 * 24 * 60 * 60))
    }
}
