//
//  ImportKeysSection.swift
//  OpenCookbook
//
//  The Claude Keys section of Settings
//

import SwiftUI

/// Destinations pushed from Settings.
enum SettingsRoute: Hashable {
    case claudeKeys
    case addOwnKey
    case shareImportKey
    case openInvitation
}

extension View {
    /// Pushes the Claude Keys screens. Used by Settings and by the Import sheet's
    /// link to Claude Keys, which has its own navigation stack.
    func settingsRouteDestinations(keyStore: any ImportKeyStoring) -> some View {
        navigationDestination(for: SettingsRoute.self) { route in
            switch route {
            case .claudeKeys:
                ClaudeKeysView(keyStore: keyStore)
            case .addOwnKey:
                AddOwnKeyView()
            case .shareImportKey:
                ShareImportKeyView()
            case .openInvitation:
                OpenInvitationView()
            }
        }
    }
}

/// Lists the person's keys, marks the one imports use, and offers ways to add more.
struct ImportKeysSection: View {
    @Environment(SharedKeyCoordinator.self) private var coordinator
    let keyStore: any ImportKeyStoring
    /// Called with `.addOwnKey` or `.openInvitation` from the Add Key menu.
    let onAdd: (SettingsRoute) -> Void

    @State private var entries: [ImportKeyEntry] = []
    @State private var selectedID: UUID?
    @State private var entryToRemove: ImportKeyEntry?
    /// An invitation opened while another screen couldn't show it.
    @State private var reviewShare: IncomingShare?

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
                // Not role: .destructive. In a List, that role removes the row at
                // once, before the confirmation; removing the key afterwards then
                // deletes the row a second time and crashes the list.
                .swipeActions {
                    Button("Remove") { entryToRemove = entry }
                        .tint(.red)
                }
                .contextMenu {
                    if entry.id != selectedID {
                        Button("Use for Imports", systemImage: "checkmark") { select(entry) }
                    }
                    Button("Remove Key", systemImage: "trash", role: .destructive) { entryToRemove = entry }
                }
                // On the row, not the Section: modifiers on a Section apply to every
                // row in it, which presented the dialog once per row.
                .modifier(RemoveKeyConfirmation(
                    entry: entry,
                    pending: $entryToRemove,
                    message: ImportKeysText.removeMessage(for: entry, entries: entries, selectedID: selectedID),
                    onRemove: remove
                ))
            }

            if coordinator.pendingShare != nil {
                Button {
                    reviewShare = coordinator.pendingShare
                    coordinator.pendingShare = nil
                } label: {
                    Label("Review Shared Key…", systemImage: "key")
                }
            }

            // Reload hooks sit on this row, which is always present, for the same reason.
            Menu {
                Button("Enter My Key…", systemImage: "key") { onAdd(.addOwnKey) }
                Button("Open an Invitation…", systemImage: "envelope.open") { onAdd(.openInvitation) }
            } label: {
                Label("Add Key…", systemImage: "plus")
            }
            .onAppear(perform: reload)
            .onChange(of: coordinator.keyRevision) { _, _ in reload() }
            .sheet(item: $reviewShare) { share in
                ConfirmSharedKeyView(share: share)
            }
        } header: {
            Text("Your Keys")
        } footer: {
            Text(ImportKeysText.footer(entries: entries, selectedID: selectedID))
        }
    }

    private var addedLabels: [UUID: String] {
        ImportKeyEntry.addedLabels(for: entries)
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
        keyStore.remove(id: entry.id)
        coordinator.keyDidChange()
    }
}

/// Asks before removing this row's key, naming it by its masked value.
/// Presents only while `pending` is this entry.
private struct RemoveKeyConfirmation: ViewModifier {
    let entry: ImportKeyEntry
    @Binding var pending: ImportKeyEntry?
    let message: String
    let onRemove: (ImportKeyEntry) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Remove \(entry.displayName) (\(entry.maskedKey))?",
            isPresented: Binding(
                get: { pending?.id == entry.id },
                set: { if !$0 { pending = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove Key", role: .destructive) { onRemove(entry) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(message)
        }
    }
}

/// Text for the Claude Keys section, kept apart from the view so it can be tested.
enum ImportKeysText {
    static func footer(entries: [ImportKeyEntry], selectedID: UUID?) -> String {
        if entries.isEmpty {
            return "Open Cookbook uses Claude to import recipes from websites and photos. Add your Claude API key, or open an invitation someone sent you."
        }
        guard let selected = entries.first(where: { $0.id == selectedID }) else {
            return "Tap a key to use it for imports."
        }
        if case .shared(let from) = selected.source {
            return "Imports are billed to \(from ?? "the person who shared this key"). Tap another key to switch."
        }
        return "Imports use the checked key. Tap another key to switch."
    }

    static func removeMessage(for entry: ImportKeyEntry, entries: [ImportKeyEntry], selectedID: UUID?) -> String {
        let allDevices = "It's removed from all your devices."
        guard entry.id == selectedID else {
            return "\(allDevices) You can add it again later."
        }
        let otherOwnKey = entries.contains { $0.id != entry.id && $0.source == .own }
        return otherOwnKey
            ? "\(allDevices) Imports will switch to your newest own key."
            : "\(allDevices) You won't be able to import recipes until you choose another key."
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

#if DEBUG
#Preview {
    NavigationStack {
        Form {
            ImportKeysSection(keyStore: ImportKeyStore.inMemory([
                (PreviewKeys.own, .own),
                (PreviewKeys.shared, .shared(from: "David"))
            ]), onAdd: { _ in })
        }
    }
    .environment(SharedKeyCoordinator())
}
#endif
