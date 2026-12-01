//
//  AddSharedKeyViewModelTests.swift
//  OpenCookbookTests
//
//  Tests for AddSharedKeyViewModel
//

import AVFoundation
import Foundation
import Testing
@testable import OpenCookbook

extension CameraAccess {
    static let granted = status(.authorized)

    static func status(_ status: AVAuthorizationStatus) -> CameraAccess {
        CameraAccess(authorizationStatus: { status }, requestAccess: { false }, isScannerAvailable: { true })
    }

    static func notDetermined(allows: Bool) -> CameraAccess {
        CameraAccess(authorizationStatus: { .notDetermined }, requestAccess: { allows }, isScannerAvailable: { true })
    }
}

@MainActor
@Suite("AddSharedKeyViewModel Tests")
struct AddSharedKeyViewModelTests {

    static func payload(from: String? = "David") throws -> SharedKeyPayload {
        try SharedKeyPayload(key: APIKeyFormatTests.fakeKey(), from: from)
    }

    static func decoder(returning texts: [String]) -> AddSharedKeyViewModel.QRDecoder {
        { _ in texts }
    }

    static func decoder(throwing error: SharedKeyError) -> AddSharedKeyViewModel.QRDecoder {
        { _ throws(SharedKeyError) in throw error }
    }

    // MARK: - Scanning

    @Test("A valid scan stops scanning and asks to confirm")
    func validScan() async throws {
        let vm = AddSharedKeyViewModel(canScanLive: true, cameraAccess: .granted)
        await vm.startScanning()
        #expect(vm.isScanning)

        let payload = try Self.payload()
        vm.handleScanned(payload.url.absoluteString)

        #expect(!vm.isScanning)
        #expect(vm.payloadToConfirm == payload)
        #expect(vm.scanHint == nil)
    }

    @Test("Other codes show a hint and keep scanning")
    func otherCode() async {
        let vm = AddSharedKeyViewModel(canScanLive: true, cameraAccess: .granted)
        await vm.startScanning()

        vm.handleScanned("https://example.com")

        #expect(vm.isScanning)
        #expect(vm.payloadToConfirm == nil)
        #expect(vm.scanHint == "This isn't an Open Cookbook key code.")
    }

    @Test("A broken key code explains what's wrong")
    func brokenKeyCode() async {
        let vm = AddSharedKeyViewModel(canScanLive: true, cameraAccess: .granted)
        await vm.startScanning()
        vm.handleScanned("opencookbook://import-key?v=2&provider=claude&key=x")
        #expect(vm.scanHint == SharedKeyError.unsupportedVersion(2).errorDescription)
    }

    @Test("Restarting the scanner clears the hint")
    func restartClearsHint() async {
        let vm = AddSharedKeyViewModel(canScanLive: true, cameraAccess: .granted)
        await vm.startScanning()

        vm.handleScanned("first")
        #expect(vm.scanHint != nil)
        vm.stopScanning()
        await vm.startScanning()
        #expect(vm.scanHint == nil)

        // The same code is reported again after a restart.
        vm.handleScanned("first")
        #expect(vm.scanHint != nil)
    }

    @Test("A camera that won't start stops scanning and says so")
    func scannerFailedToStart() async {
        let vm = AddSharedKeyViewModel(canScanLive: true, cameraAccess: .granted)
        await vm.startScanning()

        vm.scannerFailedToStart()

        #expect(!vm.isScanning)
        #expect(vm.error == .cameraUnavailable)
    }

    @Test("Scanning isn't offered where the camera can't scan")
    func cannotScan() async {
        let vm = AddSharedKeyViewModel(canScanLive: false)
        await vm.startScanning()
        #expect(!vm.isScanning)
        #expect(vm.error == .cameraUnavailable)
    }

    // MARK: - Camera permission

    @Test("First use asks for camera access and scans when allowed")
    func asksAndAllowed() async {
        let vm = AddSharedKeyViewModel(canScanLive: true, cameraAccess: .notDetermined(allows: true))
        await vm.startScanning()
        #expect(vm.isScanning)
        #expect(vm.error == nil)
    }

    @Test("First use asks for camera access and explains a refusal")
    func asksAndRefused() async {
        let vm = AddSharedKeyViewModel(canScanLive: true, cameraAccess: .notDetermined(allows: false))
        await vm.startScanning()
        #expect(!vm.isScanning)
        #expect(vm.error == .cameraPermissionDenied)
    }

    @Test("Denied or restricted access explains how to fix it", arguments: [
        AVAuthorizationStatus.denied, .restricted
    ])
    func deniedAccess(status: AVAuthorizationStatus) async {
        let vm = AddSharedKeyViewModel(canScanLive: true, cameraAccess: .status(status))
        await vm.startScanning()
        #expect(!vm.isScanning)
        #expect(vm.error == .cameraPermissionDenied)
    }

    @Test("An unavailable scanner is reported after permission")
    func scannerUnavailable() async {
        let access = CameraAccess(
            authorizationStatus: { .authorized },
            requestAccess: { true },
            isScannerAvailable: { false }
        )
        let vm = AddSharedKeyViewModel(canScanLive: true, cameraAccess: access)
        await vm.startScanning()
        #expect(!vm.isScanning)
        #expect(vm.error == .cameraUnavailable)
    }

    // MARK: - Images (fake decoder)

    @Test("The first valid code in an image is used")
    func firstValidCode() async throws {
        let payload = try Self.payload(from: "Second")
        let vm = AddSharedKeyViewModel(
            canScanLive: false,
            decodeImage: Self.decoder(returning: ["https://example.com", payload.url.absoluteString])
        )

        await vm.handleImageData(Data())

        #expect(vm.payloadToConfirm == payload)
        #expect(vm.error == nil)
        #expect(!vm.isReadingImage)
    }

    @Test("An image with only other codes isn't a key code")
    func onlyOtherCodes() async {
        let vm = AddSharedKeyViewModel(canScanLive: false, decodeImage: Self.decoder(returning: ["https://example.com"]))
        await vm.handleImageData(Data())
        #expect(vm.payloadToConfirm == nil)
        #expect(vm.error == .notAShareCode)
    }

    @Test("An image with a broken key code reports why")
    func brokenCodeInImage() async {
        let vm = AddSharedKeyViewModel(
            canScanLive: false,
            decodeImage: Self.decoder(returning: ["https://example.com", "opencookbook://import-key?v=1&provider=gemini&key=x"])
        )
        await vm.handleImageData(Data())
        #expect(vm.error == .unsupportedProvider("gemini"))
    }

    @Test("Decoder errors are shown", arguments: [SharedKeyError.noCodeInImage, .imageUnreadable])
    func decoderErrors(error: SharedKeyError) async {
        let vm = AddSharedKeyViewModel(canScanLive: false, decodeImage: Self.decoder(throwing: error))
        await vm.handleImageData(Data())
        #expect(vm.error == error)
    }

    @Test("A new image clears the previous error")
    func clearsPreviousError() async throws {
        let payload = try Self.payload()
        let vm = AddSharedKeyViewModel(canScanLive: false, decodeImage: Self.decoder(returning: [payload.url.absoluteString]))
        vm.error = .noCodeInImage
        await vm.handleImageData(Data())
        #expect(vm.error == nil)
        #expect(vm.payloadToConfirm == payload)
    }

    // MARK: - Images (real decoder)

    @Test("A real QR image of a share code works end to end")
    func realImage() async throws {
        let payload = try Self.payload()
        let png = try QRCodeServiceTests.qrPNG(payload.url.absoluteString)
        let vm = AddSharedKeyViewModel(canScanLive: false)

        await vm.handleImageData(png)

        #expect(vm.payloadToConfirm == payload)
    }

    @Test("A real QR image of a website isn't a key code")
    func realOtherImage() async throws {
        let png = try QRCodeServiceTests.qrPNG("https://example.com")
        let vm = AddSharedKeyViewModel(canScanLive: false)
        await vm.handleImageData(png)
        #expect(vm.error == .notAShareCode)
    }

    @Test("An image file is read from disk")
    func imageFile() async throws {
        let payload = try Self.payload()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        try QRCodeServiceTests.qrPNG(payload.url.absoluteString).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let vm = AddSharedKeyViewModel(canScanLive: false)
        await vm.handleImageFile(url)

        #expect(vm.payloadToConfirm == payload)
    }

    @Test("A missing file is unreadable")
    func missingFile() async {
        let vm = AddSharedKeyViewModel(canScanLive: false)
        await vm.handleImageFile(URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString).png"))
        #expect(vm.error == .imageUnreadable)
    }
}
