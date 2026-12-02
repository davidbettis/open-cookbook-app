//
//  ImportKeysSection.swift
//  OpenCookbook
//
//  The Claude Keys and Share Access sections of Settings
//

import SwiftUI

/// Destinations pushed from Settings.
enum SettingsRoute: Hashable {
    case addOwnKey
    case addSharedKey
    case shareImportKey
}

/// Lists the person's keys, marks the one imports use, and offers ways to add more.
struct ImportKeysSection: View {
    @Environment(SharedKeyCoordinator.self) private var coordinator
    let keyStore: any ImportKeyStoring

    @State private var entries: [ImportKeyEntry] = []
    @State private var selectedID: UUID?
    @State private var entryToRemove: ImportKeyEntry?
    @State private var reviewPayload: SharedKeyPayload?
    @State private var removeError: String?

    var body: some View {
        Section {
            ForEach(entries) { entry in
                ImportKeyRow(
                    entry: entry,
                    addedLabel: addedLabels[entry.id] ?? "",
                    isSelected: entry.id == selectedID
                ) {
                    select(entry)
                }
                .swipeActions {
                    Button("Remove", role: .destructive) { entryToRemove = entry }
                }
                .contextMenu {
                    if entry.id != selectedID {
                        Button("Use for Imports", systemImage: "checkmark") { select(entry) }
                    }
                    Button("Remove Key", systemImage: "trash", role: .destructive) { entryToRemove = entry }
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

            NavigationLink(value: SettingsRoute.addOwnKey) {
                Label("Add My Key…", systemImage: "plus")
            }

            NavigationLink(value: SettingsRoute.addSharedKey) {
                Label("Add Shared Key…", systemImage: "qrcode.viewfinder")
            }
        } header: {
            Text("Claude Keys")
        } footer: {
            Text(footerText)
        }
        .onAppear(perform: reload)
        .onChange(of: coordinator.keyRevision) { _, _ in reload() }
        .confirmationDialog(
            entryToRemove.map { "Remove \($0.displayName) (\($0.maskedKey))?" } ?? "Remove Key?",
            isPresented: Binding(
                get: { entryToRemove != nil },
                set: { if !$0 { entryToRemove = nil } }
            ),
            titleVisibility: .visible,
            presenting: entryToRemove
        ) { entry in
            Button("Remove Key", role: .destructive) { remove(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            Text(removeMessage(for: entry))
        }
        .sheet(item: $reviewPayload) { payload in
            ConfirmSharedKeyView(payload: payload)
        }
        .alert("Couldn't Remove Key", isPresented: Binding(
            get: { removeError != nil },
            set: { if !$0 { removeError = nil } }
        )) {
            Button("OK") { removeError = nil }
        } message: {
            Text(removeError ?? "")
        }
    }

    private var addedLabels: [UUID: String] {
        ImportKeyEntry.addedLabels(for: entries)
    }

    private var footerText: String {
        if entries.isEmpty {
            return "Open Cookbook uses Claude to import recipes from websites and photos. Add your own key, or add one someone shared with you."
        }
        if selectedID == nil {
            return "Tap a key to use it for imports."
        }
        if let selected = entries.first(where: { $0.id == selectedID }), case .shared(let from) = selected.source {
            return "Imports are billed to \(from ?? "the person who shared this key"). Tap another key to switch."
        }
        return "Imports use the checked key. Tap another key to switch."
    }

    private func removeMessage(for entry: ImportKeyEntry) -> String {
        guard entry.id == selectedID else {
            return "You can add it again later."
        }
        let otherOwnKey = entries.contains { $0.id != entry.id && $0.source == .own }
        return otherOwnKey
            ? "Imports will switch to your newest own key."
            : "You won't be able to import recipes until you choose another key."
    }

    private func reload() {
        entries = keyStore.entries()
        selectedID = keyStore.selectedEntry()?.id
    }

    private func select(_ entry: ImportKeyEntry) {
        guard entry.id != selectedID else { return }
        keyStore.select(id: entry.id)
        coordinator.keyDidChange()
    }

    private func remove(_ entry: ImportKeyEntry) {
        do {
            try keyStore.remove(id: entry.id)
        } catch {
            removeError = error.localizedDescription
        }
        // The list changes even if the Keychain delete failed.
        coordinator.keyDidChange()
    }
}

/// One key: its name, masked value, and a checkmark when imports use it.
private struct ImportKeyRow: View {
    let entry: ImportKeyEntry
    /// "Added Dec 1, 2026", with the time when needed to tell keys apart.
    let addedLabel: String
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.displayName)
                        .foregroundStyle(.primary)
                    Text(entry.maskedKey)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text(addedLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isSelected ? "" : "Uses this key for imports")
    }
}

/// The owner's entry point for sharing a key.
struct ShareAccessSection: View {
    var body: some View {
        Section {
            NavigationLink(value: SettingsRoute.shareImportKey) {
                Label("Share an Import Key…", systemImage: "qrcode")
            }
        } header: {
            Text("Share Access")
        } footer: {
            Text("Let someone you trust import recipes using a Claude key you control.")
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        Form {
            ImportKeysSection(keyStore: ImportKeyStore.inMemory([
                (PreviewKeys.own, .own),
                (PreviewKeys.shared, .shared(from: "David"))
            ]))
            ShareAccessSection()
        }
    }
    .environment(SharedKeyCoordinator())
}
#endif
