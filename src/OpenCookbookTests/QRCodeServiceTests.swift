//
//  QRCodeServiceTests.swift
//  OpenCookbookTests
//

import Testing
import UIKit
@testable import OpenCookbook

struct QRCodeServiceTests {
    static let link = "https://www.icloud.com/share/0aBcDeFgHiJkLmNoPqRsTuVwX#Recipe_import"

    @Test("An invitation link becomes a square code with sharp edges")
    func makesSquareCode() throws {
        let image = try #require(QRCodeService.makeImage(from: Self.link, scale: 10))
        let cgImage = try #require(image.cgImage)
        #expect(cgImage.width == cgImage.height)
        // Whole modules: the side is a multiple of the module size.
        #expect(cgImage.width % 10 == 0)
    }

    @Test("The code can be read back as the same link")
    func roundTrips() throws {
        let image = try #require(QRCodeService.makeImage(from: Self.link))
        let ciImage = try #require(CIImage(image: image))
        let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil))
        let messages = detector.features(in: ciImage).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        #expect(messages == [Self.link])
    }
}

@MainActor
struct InvitationCardTests {
    @Test("The card renders as a portrait image that still holds the link")
    func rendersReadableCard() throws {
        let code = try #require(QRCodeService.makeImage(from: QRCodeServiceTests.link))
        let card = try #require(InvitationCard.render(qrImage: code, expiresAt: Date()))
        #expect(card.size.height > card.size.width)

        let ciImage = try #require(CIImage(image: card))
        let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil))
        let messages = detector.features(in: ciImage).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        #expect(messages == [QRCodeServiceTests.link])
    }
}
