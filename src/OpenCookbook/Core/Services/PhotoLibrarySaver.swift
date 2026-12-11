//
//  PhotoLibrarySaver.swift
//  OpenCookbook
//
//  Saves an image to the photo library, asking only for permission to add
//

import Photos
import UIKit

enum PhotoLibrarySaver {
    enum SaveError: LocalizedError, Equatable {
        case accessDenied
        case failed

        var errorDescription: String? {
            switch self {
            case .accessDenied:
                return "Open Cookbook can't add to your photos. Turn it on in Settings › Open Cookbook › Photos."
            case .failed:
                return "Couldn't save to Photos. Try again."
            }
        }
    }

    static func save(_ image: UIImage) async throws(SaveError) {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw .accessDenied }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
        } catch {
            throw .failed
        }
    }
}
