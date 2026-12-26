import SwiftUI

struct ShortcutsPage: View {
    @ObservedObject var controller: ShortcutSettingsController

    var body: some View {
        SettingsPage {
            SettingsSection("Everywhere", note: "Click a shortcut to change it.") {
                SettingsBox {
                    row(.windowSwitcher)
                    row(.next)
                    row(.previous)
                    fixedRow("Collection 1 to 10", [["⌃", "⌥", "1"], ["⌃", "⌥", "0"]], joinedBy: "to")
                    row(.restore)
                    row(.show, isLast: true)
                }
            }
            SettingsSection("In the switcher", note: "These keys are always the same.") {
                SettingsBox {
                    fixedRow("Select an app", [["Tab"], ["←"], ["→"]])
                    fixedRow("Look into another collection", [["↑"], ["↓"]])
                    fixedRow("Jump to Quick Access", [["⌘ Command"]])
                    fixedRow("Search", [["Any letter"]])
                    fixedRow("Open the app", [["Return"]])
                    fixedRow("Close", [["Esc"]], isLast: true)
                }
            }
        }
    }

    // MARK: Shortcuts that can change

    @ViewBuilder
    private func row(_ kind: ShortcutKind, isLast: Bool = false) -> some View {
        let shortcut = controller.shortcuts[kind]
        SettingsRow(title: kind.title) {
            if !controller.isStandard(kind) {
                iconButton("arrow.counterclockwise", "Reset") { controller.resetShortcut(kind) }
            }
            if shortcut != nil {
                iconButton("xmark.circle", "Remove the shortcut") { controller.disableShortcut(kind) }
            }
            keys(of: kind, shortcut)
        }
        .frame(minHeight: 50)
        if !isLast {
            SettingsDivider()
        }
    }

    private func keys(of kind: ShortcutKind, _ shortcut: KeyboardShortcut?) -> some View {
        // Not a group: the recorder on top has to stay the same view while the keys below it change.
        ZStack {
            if controller.recordedKind == kind {
                Text("Press the new keys")
                    .foregroundStyle(Color.accentColor)
                    .frame(height: 30)
            } else if let shortcut {
                KeyCaps(keys: shortcut.keyCaps)
            } else {
                KeyCap(text: "None").opacity(0.5)
            }
        }
        .overlay {
            ShortcutRecorder(
                title: "\(kind.title), \(shortcut?.displayName ?? "no shortcut")",
                isRecording: Binding(
                    get: { controller.recordedKind == kind },
                    set: { controller.setRecording($0, kind) }
                ),
                record: { controller.setShortcut($0, for: kind) },
                clear: { controller.disableShortcut(kind) }
            )
            .help("Click, then press the new keys. Esc keeps the old ones.")
        }
    }

    private func iconButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
    }

    // MARK: Fixed keys

    @ViewBuilder
    private func fixedRow(
        _ title: String,
        _ shortcuts: [[String]],
        joinedBy word: String? = nil,
        isLast: Bool = false
    ) -> some View {
        SettingsRow(title: title) {
            ForEach(Array(shortcuts.enumerated()), id: \.offset) { index, keys in
                if index > 0, let word {
                    Text(word).foregroundStyle(.secondary)
                }
                KeyCaps(keys: keys)
            }
        }
        .frame(minHeight: 50)
        .accessibilityElement(children: .combine)
        if !isLast {
            SettingsDivider()
        }
    }
}

/// A shortcut, drawn like the keys of a keyboard.
struct KeyCaps: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                KeyCap(text: key)
            }
        }
    }
}

struct KeyCap: View {
    private static let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

    let text: String

    var body: some View {
        Text(text)
            .fontWeight(.medium)
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 9)
            .frame(minWidth: 34)
            .frame(height: 27)
            .background(Color(nsColor: .controlBackgroundColor), in: Self.shape)
            .overlay(Self.shape.strokeBorder(Color.primary.opacity(0.18)))
            // The lower edge makes it look like a key.
            .padding(.bottom, 2.5)
            .background(Color.primary.opacity(0.22), in: Self.shape)
    }
}
