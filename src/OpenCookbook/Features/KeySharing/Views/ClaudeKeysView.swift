//
//  ClaudeKeysView.swift
//  OpenCookbook
//
//  One place for Claude keys: the person's own keys, and the keys they've shared
//

import SwiftUI

struct ClaudeKeysView: View {
    let keyStore: any ImportKeyStoring
    /// Where an Add Key menu choice goes. Pushed from here, since the menu can't hold links.
    @State private var addRoute: SettingsRoute?

    var body: some View {
        Form {
            ImportKeysSection(keyStore: keyStore) { addRoute = $0 }
            ShareAccessSection()
        }
        .navigationTitle("Claude Keys")
        .navigationDestination(item: $addRoute) { route in
            switch route {
            case .openInvitation:
                OpenInvitationView()
            default:
                AddOwnKeyView()
            }
        }
    }
}

/// The Settings row that opens Claude Keys, showing which key imports use.
struct ClaudeKeysRow: View {
    @Environment(SharedKeyCoordinator.self) private var coordinator
    let keyStore: any ImportKeyStoring

    var body: some View {
        NavigationLink(value: SettingsRoute.claudeKeys) {
            LabeledContent("Claude Keys") {
                // Reading keyRevision redraws the row when keys change.
                let _ = coordinator.keyRevision
                Text(keyStore.selectedEntry()?.displayName ?? "None")
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        ClaudeKeysView(keyStore: ImportKeyStore.inMemory([(PreviewKeys.own, .own)]))
    }
    .environment(SharedKeyCoordinator())
}
#endif
