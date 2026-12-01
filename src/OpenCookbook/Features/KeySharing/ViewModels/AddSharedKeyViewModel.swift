//
//  AddSharedKeyViewModel.swift
//  OpenCookbook
//
//  Turns a scanned code or an image of one into a shared key to confirm
//

import AVFoundation
import Foundation
import Observation
import VisionKit

/// Camera permission and scanner availability, injectable for tests.
struct CameraAccess: Sendable {
    var authorizationStatus: @MainActor @Sendable () -> AVAuthorizationStatus
    var requestAccess: @MainActor @Sendable () async -> Bool
    /// False when scanning is restricted or the camera is in use elsewhere.
    var isScannerAvailable: @MainActor @Sendable () -> Bool

    static let system = CameraAccess(
        authorizationStatus: { AVCaptureDevice.authorizationStatus(for: .video) },
        requestAccess: { await AVCaptureDevice.requestAccess(for: .video) },
        isScannerAvailable: { DataScannerViewController.isAvailable }
    )
}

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
    @ObservationIgnored private let cameraAccess: CameraAccess

    init(
        canScanLive: Bool = AddSharedKeyViewModel.liveScanningSupported,
        cameraAccess: CameraAccess = .system,
        decodeImage: @escaping QRDecoder = { data throws(SharedKeyError) in
            try await QRCodeService.decodePayloads(in: data)
        }
    ) {
        self.canScanLive = canScanLive
        self.cameraAccess = cameraAccess
        self.decodeImage = decodeImage
    }

    static var liveScanningSupported: Bool {
        !ProcessInfo.processInfo.isiOSAppOnMac && DataScannerViewController.isSupported
    }

    // MARK: - Live scanning

    /// Starts the live scanner, asking for camera access the first time.
    func startScanning() async {
        error = nil
        guard canScanLive else {
            error = .cameraUnavailable
            return
        }

        switch cameraAccess.authorizationStatus() {
        case .authorized:
            break
        case .notDetermined:
            guard await cameraAccess.requestAccess() else {
                error = .cameraPermissionDenied
                return
            }
        default:
            // .denied or .restricted
            error = .cameraPermissionDenied
            return
        }

        guard cameraAccess.isScannerAvailable() else {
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

    /// The camera was available but wouldn't start: show why instead of a blank viewfinder.
    func scannerFailedToStart() {
        stopScanning()
        error = .cameraUnavailable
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
