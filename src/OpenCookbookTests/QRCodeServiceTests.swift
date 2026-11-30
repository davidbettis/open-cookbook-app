//
//  QRCodeServiceTests.swift
//  OpenCookbookTests
//
//  Tests for QRCodeService generation and detection
//

import Foundation
import Testing
import UIKit
@testable import OpenCookbook

@Suite("QRCodeService Tests")
struct QRCodeServiceTests {

    /// PNG data for a QR code containing `text`.
    static func qrPNG(_ text: String, scale: CGFloat = 10) throws -> Data {
        let image = try #require(QRCodeService.makeImage(from: text, scale: scale))
        return try #require(image.pngData())
    }

    /// PNG data for a plain white square.
    static func whitePNG(size: CGFloat = 200) throws -> Data {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }
        return try #require(image.pngData())
    }

    @Test("A generated share code reads back exactly")
    func roundTripsPayload() async throws {
        let payload = try SharedKeyPayload(key: APIKeyFormatTests.fakeKey(length: 108), from: "Ann & Bob 🍳")
        let text = payload.url.absoluteString

        let decoded = try await QRCodeService.decodePayloads(in: Self.qrPNG(text))

        #expect(decoded == [text])
        #expect(try SharedKeyPayload(string: decoded[0]) == payload)
    }

    @Test("Generated image has a quiet zone and whole-pixel modules")
    func imageGeometry() throws {
        let image = try #require(QRCodeService.makeImage(from: "hello", scale: 10.4))
        let cgImage = try #require(image.cgImage)
        // "hello" fits a version 1 code: 21 modules + 2 × 4 quiet-zone modules, 10 px each
        #expect(cgImage.width == (21 + 8) * 10)
        #expect(cgImage.height == cgImage.width)
    }

    @Test("Any QR code is returned; filtering is the caller's job")
    func returnsOtherCodes() async throws {
        let decoded = try await QRCodeService.decodePayloads(in: Self.qrPNG("https://example.com"))
        #expect(decoded == ["https://example.com"])
    }

    @Test("Data that isn't an image is unreadable")
    func garbageData() async {
        await #expect(throws: SharedKeyError.imageUnreadable) {
            try await QRCodeService.decodePayloads(in: Data("definitely not an image".utf8))
        }
        await #expect(throws: SharedKeyError.imageUnreadable) {
            try await QRCodeService.decodePayloads(in: Data())
        }
    }

    @Test("An image without a code reports no code")
    func blankImage() async throws {
        let data = try Self.whitePNG()
        await #expect(throws: SharedKeyError.noCodeInImage) {
            try await QRCodeService.decodePayloads(in: data)
        }
    }

    @Test("A JPEG screenshot-style image still decodes")
    func jpegDecodes() async throws {
        let image = try #require(QRCodeService.makeImage(from: "opencookbook://import-key?v=1", scale: 6))
        let jpeg = try #require(image.jpegData(compressionQuality: 0.6))
        let decoded = try await QRCodeService.decodePayloads(in: jpeg)
        #expect(decoded == ["opencookbook://import-key?v=1"])
    }
}
