//
//  SharedKeyError.swift
//  OpenCookbook
//
//  Errors for sharing an import key by QR code
//

import Foundation

enum SharedKeyError: LocalizedError, Equatable {
    /// Not an `opencookbook://import-key` payload at all.
    case notAShareCode
    /// An import-key payload with missing, duplicated, or invalid parameters.
    case malformed
    /// Made by a newer version of the app.
    case unsupportedVersion(Int)
    /// For an import provider this version doesn't know.
    case unsupportedProvider(String)
    /// The payload's key doesn't look like an Anthropic API key.
    case invalidKeyFormat
    case noCodeInImage
    case imageUnreadable
    case cameraUnavailable
    case cameraPermissionDenied

    var errorDescription: String? {
        switch self {
        case .notAShareCode:
            return "This isn't an Open Cookbook key code."
        case .malformed:
            return "This link isn't a valid Open Cookbook key."
        case .unsupportedVersion:
            return "This code was made by a newer version of Open Cookbook. Update the app and try again."
        case .unsupportedProvider:
            return "This code is for an import service this version doesn't support."
        case .invalidKeyFormat:
            return "This code contains an invalid key. Ask for a new code."
        case .noCodeInImage:
            return "No Open Cookbook key code found in this image."
        case .imageUnreadable:
            return "Couldn't read this image."
        case .cameraUnavailable:
            return "The camera isn't available right now."
        case .cameraPermissionDenied:
            return "Open Cookbook needs camera access to scan codes. You can turn it on in Settings."
        }
    }
}
