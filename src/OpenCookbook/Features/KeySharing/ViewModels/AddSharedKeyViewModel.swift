//
//  AddSharedKeyViewModel.swift
//  OpenCookbook
//
//  Turns a scanned code or an image of one into a shared key to confirm
//

import Foundation
import Observation
import VisionKit

@MainActor
@Observable
final class AddSharedKeyViewModel {
    /// Finds QR code text in encoded image data.
    typealias QRDecoder = @Sendable (Data) async throws(SharedKeyError) -> [String]

    /// Whether this device can scan live with the camera. False on Mac and on
    /// devices without a supported camera.
    let canScanLive: Bool
    var isScanning = false
    /// Shown under the live scanner when it sees a code that isn't a key code.
    private(set) var scanHint: String?
    var error: SharedKeyError?
    private(set) var isReadingImage = false
    /// A valid key waiting for confirmation; drives the confirmation sheet.
    var payloadToConfirm: SharedKeyPayload?

    @ObservationIgnored private var lastRejectedScan: String?
    @ObservationIgnored private let decodeImage: QRDecoder

    init(
        canScanLive: Bool = AddSharedKeyViewModel.liveScanningSupported,
        decodeImage: @escaping QRDecoder = { data throws(SharedKeyError) in
            try await QRCodeService.decodePayloads(in: data)
        }
    ) {
        self.canScanLive = canScanLive
        self.decodeImage = decodeImage
    }

    static var liveScanningSupported: Bool {
        !ProcessInfo.processInfo.isiOSAppOnMac && DataScannerViewController.isSupported
    }

    // MARK: - Live scanning

    /// Starts the live scanner. Camera permission handling arrives with the
    /// scanner itself (Task 16).
    func startScanning() async {
        error = nil
        guard canScanLive else {
            error = .cameraUnavailable
            return
        }
        scanHint = nil
        lastRejectedScan = nil
        isScanning = true
    }

    func stopScanning() {
        isScanning = false
        scanHint = nil
    }

    /// Handles text the live scanner read from a QR code.
    func handleScanned(_ text: String) {
        do {
            let payload = try SharedKeyPayload(string: text)
            isScanning = false
            scanHint = nil
            lastRejectedScan = nil
            payloadToConfirm = payload
        } catch {
            // The scanner reports the same code repeatedly while it's in view.
            guard text != lastRejectedScan else { return }
            lastRejectedScan = text
            scanHint = error.errorDescription
        }
    }

    // MARK: - Images

    /// Reads a QR code from encoded image data (from Photos or a dropped image).
    func handleImageData(_ data: Data) async {
        error = nil
        isReadingImage = true
        defer { isReadingImage = false }

        let texts: [String]
        do {
            texts = try await decodeImage(data)
        } catch {
            self.error = error
            return
        }

        var importKeyError: SharedKeyError?
        for text in texts {
            do {
                payloadToConfirm = try SharedKeyPayload(string: text)
                return
            } catch {
                // Remember why an import-key code failed: that's more useful
                // than "not a key code".
                if importKeyError == nil, error != .notAShareCode {
                    importKeyError = error
                }
            }
        }
        self.error = importKeyError ?? .notAShareCode
    }

    /// Reads a QR code from an image file chosen with the file importer.
    func handleImageFile(_ url: URL) async {
        let data = url.withSecurityScopedAccess { try? Data(contentsOf: url) }
        guard let data else {
            error = .imageUnreadable
            return
        }
        await handleImageData(data)
    }
}
