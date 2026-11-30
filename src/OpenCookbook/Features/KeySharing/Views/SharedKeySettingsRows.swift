//
//  SharedKeySettingsRows.swift
//  OpenCookbook
//
//  Shared-key rows for the Import Recipe section of Settings
//

import SwiftUI

/// Destinations pushed from Settings.
enum SettingsRoute: Hashable {
    case addSharedKey
    case shareImportKey
}

struct SharedKeySettingsRows: View {
    @Environment(SharedKeyCoordinator.self) private var coordinator
    let keyStore: any ImportKeyStoring

    @State private var status: SharedKeyStatus = .notShared
    @State private var showRemoveConfirmation = false
    @State private var reviewPayload: SharedKeyPayload?
    @State private var removeError: String?

    var body: some View {
        Group {
            if case .shared(let from) = status {
                Label(from.map { "Shared by \($0)" } ?? "Using a shared key", systemImage: "person.2")
                    .foregroundStyle(.secondary)

                Button("Remove Shared Key", role: .destructive) {
                    showRemoveConfirmation = true
                }
            }

            if coordinator.pendingPayload != nil {
                Button {
                    reviewPayload = coordinator.pendingPayload
                    coordinator.pendingPayload = nil
                } label: {
                    Label("Review Shared Key…", systemImage: "key")
                }
            }

            NavigationLink(value: SettingsRoute.addSharedKey) {
                Label("Add Shared Key…", systemImage: "qrcode.viewfinder")
            }

            NavigationLink(value: SettingsRoute.shareImportKey) {
                Label("Share an Import Key…", systemImage: "qrcode")
            }
        }
        .onAppear(perform: refreshStatus)
        .onChange(of: coordinator.keyRevision) { _, _ in refreshStatus() }
        .confirmationDialog(
            "Remove Shared Key?",
            isPresented: $showRemoveConfirmation,
            titleVisibility: .visible
        ) {
            Button("Remove Shared Key", role: .destructive, action: removeSharedKey)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You won't be able to import recipes until you add another key.")
        }
        .sheet(item: $reviewPayload) { payload in
            ConfirmSharedKeyView(payload: payload)
        }
        .alert("Couldn't Remove Key", isPresented: .constant(removeError != nil)) {
            Button("OK") { removeError = nil }
        } message: {
            Text(removeError ?? "")
        }
    }

    private func refreshStatus() {
        status = keyStore.sharedKeyStatus()
    }

    private func removeSharedKey() {
        do {
            try keyStore.deleteKey()
            coordinator.keyDidChange()
        } catch {
            removeError = error.localizedDescription
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        Form {
            Section("Import Recipe") {
                SharedKeySettingsRows(keyStore: PreviewImportKeyStore(key: PreviewKeys.shared, sharedFrom: .some("David")))
            }
        }
    }
    .environment(SharedKeyCoordinator())
}
#endif
