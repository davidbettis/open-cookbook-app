//
//  QRCodeService.swift
//  OpenCookbook
//
//  Draws QR codes for handing over an invitation in person
//

import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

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
}
