//
//  KeyShareCleanup.swift
//  OpenCookbook
//
//  Cleans up the owner's invitations when the app starts or comes back
//

import SwiftUI

/// Received and expired invitations are deleted from iCloud, so their links stop
/// working, even if the owner never opens Claude Keys again.
private struct KeyShareCleanup: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel = ShareAccessViewModel()

    func body(content: Content) -> some View {
        content.onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            // Runs in the background; nothing waits on it and errors are ignored.
            Task { await viewModel.cleanUpIfDue() }
        }
    }
}

extension View {
    func keyShareCleanup() -> some View {
        modifier(KeyShareCleanup())
    }
}
