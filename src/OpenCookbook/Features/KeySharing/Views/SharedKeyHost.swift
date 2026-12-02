//
//  SharedKeyHost.swift
//  OpenCookbook
//
//  Shows a shared key invitation from whatever screen is on top
//

import SwiftUI

/// Attach to the app root and to the content of each sheet or full-screen cover.
/// While it's on screen the view registers with SharedKeyCoordinator; only the
/// newest registered view presents, so an invitation that arrives while, say, the
/// Import sheet is open appears over that sheet instead of waiting behind it.
private struct SharedKeyHost: ViewModifier {
    @Environment(SharedKeyCoordinator.self) private var coordinator
    @State private var id = UUID()
    /// False keeps a waiting invitation in memory, for example until onboarding finishes.
    let isEnabled: Bool

    func body(content: Content) -> some View {
        content
            .onAppear { coordinator.registerHost(id) }
            .onDisappear { coordinator.unregisterHost(id) }
            .sheet(item: shareBinding) { share in
                ConfirmSharedKeyView(share: share)
                    .environment(coordinator)
            }
    }

    private var shareBinding: Binding<IncomingShare?> {
        Binding(
            get: { isEnabled && coordinator.activeHost == id ? coordinator.pendingShare : nil },
            set: { coordinator.pendingShare = $0 }
        )
    }
}

extension View {
    /// Lets this screen show shared key invitations while it's on top.
    func sharedKeyHost(isEnabled: Bool = true) -> some View {
        modifier(SharedKeyHost(isEnabled: isEnabled))
    }
}
