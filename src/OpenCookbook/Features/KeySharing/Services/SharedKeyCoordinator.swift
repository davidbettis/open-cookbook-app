//
//  SharedKeyCoordinator.swift
//  OpenCookbook
//
//  App-wide state for import keys: announces key changes
//

import Foundation
import Observation

@MainActor
@Observable
final class SharedKeyCoordinator {
    /// Increments whenever the stored key changes, so views showing it can reload.
    private(set) var keyRevision = 0

    /// Call after the stored key is added, replaced, or removed.
    func keyDidChange() {
        keyRevision += 1
    }
}
