//
//  QRScannerView.swift
//  OpenCookbook
//
//  Live camera QR scanner. UIKit is needed here: SwiftUI has no scanner view.
//

import SwiftUI
import VisionKit

struct QRScannerView: UIViewControllerRepresentable {
    /// Called with the text of each QR code that comes into view.
    let onScan: @MainActor (String) -> Void
    /// Called if the camera can't start, for example because another app is using it.
    var onStartFailure: @MainActor () -> Void = {}

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onScan = onScan
        guard !scanner.isScanning else { return }
        // Start once the scanner is in the view hierarchy.
        Task { @MainActor [onStartFailure] in
            do {
                try scanner.startScanning()
            } catch {
                onStartFailure()
            }
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan)
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onScan: @MainActor (String) -> Void

        init(onScan: @escaping @MainActor (String) -> Void) {
            self.onScan = onScan
        }

        func dataScanner(
            _ dataScanner: DataScannerViewController,
            didAdd addedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let text = barcode.payloadStringValue {
                    onScan(text)
                }
            }
        }
    }
}
