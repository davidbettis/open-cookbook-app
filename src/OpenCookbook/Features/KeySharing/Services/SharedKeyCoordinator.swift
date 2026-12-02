//
//  SharedKeyCoordinator.swift
//  OpenCookbook
//
//  App-wide state for import keys: announces key changes and holds a shared
//  key invitation waiting for the person to review it
//

import CloudKit
import Foundation
import Observation

@MainActor
@Observable
final class SharedKeyCoordinator {
    /// Increments whenever the stored key changes, so views showing it can reload.
    private(set) var keyRevision = 0

    /// An invitation the person opened, waiting for them to review it. Memory only.
    var pendingShare: IncomingShare?

    /// Call after the stored key is added, replaced, or removed.
    func keyDidChange() {
        keyRevision += 1
    }

    /// Takes an invitation the system handed to the app. Ignores shares that
    /// aren't Open Cookbook key invitations.
    func receive(_ metadata: CKShare.Metadata) {
        guard metadata.share.recordID.zoneID.zoneName == CloudKitKeySharing.zoneName else { return }
        pendingShare = IncomingShare(metadata: metadata)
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

    // MARK: - Delivery from the scene delegate

    /// The scene delegate can't read SwiftUI's environment, so the app registers
    /// its coordinator here. An invitation that arrives first (on a cold launch)
    /// waits until then.
    private static weak var current: SharedKeyCoordinator?
    private static var undelivered: CKShare.Metadata?

    func becomeCurrent() {
        Self.current = self
        if let metadata = Self.undelivered {
            Self.undelivered = nil
            receive(metadata)
        }
    }

    static func deliver(_ metadata: CKShare.Metadata) {
        if let current {
            current.receive(metadata)
        } else {
            undelivered = metadata
        }
    }
}
