//
//  QRCodeService.swift
//  OpenCookbook
//
//  Generates QR codes and reads them back out of images
//

import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UIKit
import Vision

enum QRCodeService {
    /// White border around the code, in modules. The QR spec asks for 4 so
    /// scanners can find the code against any background.
    static let quietZoneModules: CGFloat = 4

    /// Renders `string` as a black-on-white QR code (error correction level M).
    /// `scale` is the size of one module in pixels and is rounded to a whole
    /// number so edges stay sharp. Returns nil if Core Image can't render it.
    static func makeImage(from string: String, scale: CGFloat = 10) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let code = filter.outputImage else { return nil }

        let moduleSize = max(scale.rounded(), 1)
        // The generator already adds a 1-module border; pad the rest of the quiet zone.
        let margin = (quietZoneModules - 1) * moduleSize
        let scaled = code.transformed(by: CGAffineTransform(scaleX: moduleSize, y: moduleSize))
        let canvas = scaled.extent.insetBy(dx: -margin, dy: -margin)
        let composed = scaled.composited(over: CIImage(color: .white).cropped(to: canvas))

        guard let cgImage = CIContext().createCGImage(composed, from: canvas) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    /// Finds QR codes in encoded image data (PNG, JPEG, HEIC, …) and returns their
    /// text. Runs off the main actor.
    ///
    /// - Throws: `.imageUnreadable` if the data isn't a decodable image,
    ///   `.noCodeInImage` if it contains no readable QR code.
    static func decodePayloads(in imageData: Data) async throws(SharedKeyError) -> [String] {
        // Detached on purpose: with nonisolated(nonsending) defaults, a plain
        // nonisolated async function could run Vision on the caller's actor.
        let result = await Task.detached(priority: .userInitiated) {
            detectPayloads(in: imageData)
        }.value
        return try result.get()
    }

    private nonisolated static func detectPayloads(in imageData: Data) -> Result<[String], SharedKeyError> {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return .failure(.imageUnreadable)
        }

        let payloads = visionPayloads(in: cgImage) ?? coreImagePayloads(in: cgImage)
        return payloads.isEmpty ? .failure(.noCodeInImage) : .success(payloads)
    }

    /// Vision's current barcode detector, which handles photos of codes best.
    /// Returns nil when Vision can't run it, e.g. in the Simulator
    /// ("Could not create inference context").
    private nonisolated static func visionPayloads(in cgImage: CGImage) -> [String]? {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        do {
            try VNImageRequestHandler(cgImage: cgImage).perform([request])
        } catch {
            return nil
        }
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }

    /// Core Image's QR detector: a fallback that runs everywhere.
    private nonisolated static func coreImagePayloads(in cgImage: CGImage) -> [String] {
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
        let features = detector?.features(in: CIImage(cgImage: cgImage)) ?? []
        return features.compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }
}
