//
//  RevealableKeyField.swift
//  OpenCookbook
//
//  A key field with a show/hide button, where deleting clears the whole key
//

import SwiftUI

struct RevealableKeyField: View {
    let title: String
    @Binding var text: String

    @Environment(\.scenePhase) private var scenePhase
    @State private var isRevealed = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack {
            Group {
                if isRevealed {
                    TextField(title, text: clearingBinding)
                        .font(.body.monospaced())
                } else {
                    SecureField(title, text: clearingBinding)
                }
            }
            .focused($isFocused)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)

            Button {
                // Swapping fields drops focus; keep the keyboard up if it was.
                let wasFocused = isFocused
                isRevealed.toggle()
                if wasFocused { isFocused = true }
            } label: {
                Image(systemName: isRevealed ? "eye.slash" : "eye")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(isRevealed ? "Hide Key" : "Show Key")
        }
        // Hide the key again when the app goes to the background, so it isn't
        // left showing in the app switcher.
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { isRevealed = false }
        }
    }

    /// Deleting any part of a key leaves it useless, so a delete clears it all.
    private var clearingBinding: Binding<String> {
        Binding(
            get: { text },
            set: { text = Self.applyingEdit(from: text, to: $0) }
        )
    }

    /// The field's new text after an edit: empty if the edit only removed
    /// characters, otherwise the edit as typed or pasted.
    nonisolated static func applyingEdit(from old: String, to new: String) -> String {
        guard new.count < old.count else { return new }
        // Pure deletion: what's left is a start and an end of the old text.
        let prefix = zip(old, new).prefix { $0 == $1 }.count
        let suffix = zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count
        return prefix + suffix >= new.count ? "" : new
    }
}

#Preview {
    @Previewable @State var key = "sk-ant-api03-example"
    Form {
        RevealableKeyField(title: "Workspace API Key", text: $key)
    }
}
