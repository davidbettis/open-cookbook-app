//
//  SharedKeyCoordinator.swift
//  OpenCookbook
//
//  App-wide state for shared import keys: routes incoming links, holds a key
//  waiting for confirmation, and announces key changes
//

import Foundation
import Observation
import os.log

private let logger = Logger(subsystem: "com.opencookbook", category: "KeySharing")

@MainActor
@Observable
final class SharedKeyCoordinator {
    /// A key received by link and waiting for the person to confirm it.
    /// Held in memory only: it is never written to disk.
    var pendingPayload: SharedKeyPayload?
    /// Why the last import-key link was rejected, for an alert.
    var linkError: SharedKeyError?
    /// Increments whenever the stored key changes, so views showing it can reload.
    private(set) var keyRevision = 0

    /// Takes every `opencookbook://` link and leaves everything else (such as
    /// recipe files) to the caller.
    ///
    /// - Returns: true if the URL used the app's scheme, valid or not.
    func handle(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == SharedKeyPayload.scheme else { return false }
        guard SharedKeyPayload.isShareKeyURL(url) else {
            // An unknown route (a mistyped link, or one from a newer version).
            linkError = .notAShareCode
            logger.info("Received app link: unknown route")
            return true
        }

        // Never log the URL: it contains the key.
        do {
            pendingPayload = try SharedKeyPayload(url: url)
            linkError = nil
            logger.info("Received import-key link: valid")
        } catch {
            linkError = error
            logger.info("Received import-key link: rejected (\(Self.logCategory(for: error), privacy: .public))")
        }
        return true
    }

    // MARK: - Presentation hosts

    /// Views that can show the confirmation sheet, in the order they appeared.
    /// SwiftUI can't show a sheet from a view that's already showing one, so only
    /// the newest host (the one on top) presents.
    private(set) var hosts: [UUID] = []

    var activeHost: UUID? { hosts.last }

    func registerHost(_ id: UUID) {
        hosts.removeAll { $0 == id }
        hosts.append(id)
    }

    func unregisterHost(_ id: UUID) {
        hosts.removeAll { $0 == id }
    }

    /// Call after the stored key is added, replaced, or removed.
    func keyDidChange() {
        keyRevision += 1
    }

    /// A short, secret-free label for logs.
    private static func logCategory(for error: SharedKeyError) -> String {
        switch error {
        case .notAShareCode: return "not a share code"
        case .malformed: return "malformed"
        case .unsupportedVersion(let version): return "unsupported version \(version)"
        case .unsupportedProvider: return "unsupported provider"
        case .invalidKeyFormat: return "invalid key format"
        case .noCodeInImage, .imageUnreadable, .cameraUnavailable, .cameraPermissionDenied: return "other"
        }
    }
}
