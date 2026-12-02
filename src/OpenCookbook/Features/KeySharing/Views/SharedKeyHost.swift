//
//  SharedKeyHost.swift
//  OpenCookbook
//
//  Shows a shared key from a link, or a bad-link alert, from whatever screen is on top
//

import SwiftUI

/// Attach to the app root and to the content of each sheet or full-screen cover.
/// While it's on screen the view registers with SharedKeyCoordinator; only the
/// newest registered view presents, so a link that arrives while, say, the Import
/// sheet is open appears over that sheet instead of waiting silently behind it.
private struct SharedKeyHost: ViewModifier {
    @Environment(SharedKeyCoordinator.self) private var coordinator
    @State private var id = UUID()
    /// False keeps a waiting key in memory, for example until onboarding finishes.
    let isEnabled: Bool

    func body(content: Content) -> some View {
        content
            .onAppear { coordinator.registerHost(id) }
            .onDisappear { coordinator.unregisterHost(id) }
            .sheet(item: payloadBinding) { payload in
                ConfirmSharedKeyView(payload: payload)
                    .environment(coordinator)
            }
            .alert(
                "Shared Key",
                isPresented: linkErrorBinding,
                presenting: coordinator.linkError
            ) { _ in
                Button("OK") { coordinator.linkError = nil }
            } message: { error in
                Text(error.errorDescription ?? "This link isn't a valid Open Cookbook key.")
            }
    }

    private var isActive: Bool {
        isEnabled && coordinator.activeHost == id
    }

    private var payloadBinding: Binding<SharedKeyPayload?> {
        Binding(
            get: { isActive ? coordinator.pendingPayload : nil },
            set: { coordinator.pendingPayload = $0 }
        )
    }

    private var linkErrorBinding: Binding<Bool> {
        Binding(
            get: { isActive && coordinator.linkError != nil },
            set: { if !$0 { coordinator.linkError = nil } }
        )
    }
}

extension View {
    /// Lets this screen show shared keys and bad-link alerts while it's on top.
    func sharedKeyHost(isEnabled: Bool = true) -> some View {
        modifier(SharedKeyHost(isEnabled: isEnabled))
    }
}
