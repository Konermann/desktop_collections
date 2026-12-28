import SwiftUI

/// The keyboard of the user on top, and below it all shortcuts. Each of them shows what belongs to it in the other.
struct ShortcutsPage: View {
    @ObservedObject var controller: ShortcutSettingsController

    var body: some View {
        GeometryReader { page in
            VStack(spacing: 0) {
                KeyboardBox(keyboard: controller.keyboard, height: min(262, page.size.height * 0.38))
                ShortcutList(controller: controller, keyboard: controller.keyboard)
            }
        }
    }
}

private struct KeyboardBox: View {
    @ObservedObject var keyboard: KeyboardModel
    let height: CGFloat

    var body: some View {
        VStack(spacing: 8) {
            KeyboardPicture(model: keyboard)
                .frame(maxWidth: .infinity)
                .frame(height: height)
            Text(keyboard.explanation)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, SettingsStyle.pageInset)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }
}

private struct ShortcutList: View {
    @ObservedObject var controller: ShortcutSettingsController
    @ObservedObject var keyboard: KeyboardModel

    var body: some View {
        let shown = Set(keyboard.shownActions.map(\.id))
        SettingsPage {
            SettingsSection("Everywhere", note: "Click a shortcut to change it.") {
                SettingsBox {
                    row(.windowSwitcher, shown)
                    row(.next, shown)
                    row(.previous, shown)
                    fixedRow(.collections, [["⌃", "⌥", "1"], ["⌃", "⌥", "0"]], joinedBy: "to", shown)
                    row(.restore, shown)
                    row(.show, shown, isLast: true)
                }
            }
            SettingsSection("In the switcher", note: "These keys are always the same.") {
                SettingsBox {
                    fixedRow(.select, [["Tab"], ["←"], ["→"]], shown)
                    fixedRow(.browse, [["↑"], ["↓"]], shown)
                    fixedRow(.quickAccess, [["⌘ Command"]], shown)
                    fixedRow(.search, [["Any letter"]], shown)
                    fixedRow(.open, [["Return"]], shown)
                    fixedRow(.close, [["Esc"]], shown, isLast: true)
                }
            }
        }
    }

    /// Lights up its keys on the keyboard, and is lit while they are.
    private func line(_ id: KeyAction.ID, isShown: Bool, @ViewBuilder control: () -> some View) -> some View {
        SettingsRow(title: id.title, control: control)
            .frame(minHeight: 50)
            .background(
                Color.accentColor.opacity(isShown ? 0.16 : 0),
                in: RoundedRectangle(cornerRadius: SettingsStyle.boxRadius - 3, style: .continuous).inset(by: 3)
            )
            .animation(.easeOut(duration: 0.16), value: isShown)
            .contentShape(Rectangle())
            .onHover { isPointedAt in
                if isPointedAt {
                    keyboard.pointedAction = id
                } else if keyboard.pointedAction == id {
                    keyboard.pointedAction = nil
                }
            }
    }

    // MARK: Shortcuts that can change

    @ViewBuilder
    private func row(_ kind: ShortcutKind, _ shown: Set<KeyAction.ID>, isLast: Bool = false) -> some View {
        let shortcut = controller.shortcuts[kind]
        line(.shortcut(kind), isShown: shown.contains(.shortcut(kind))) {
            if !controller.isStandard(kind) {
                iconButton("arrow.counterclockwise", "Reset") { controller.resetShortcut(kind) }
            }
            if shortcut != nil {
                iconButton("xmark.circle", "Remove the shortcut") { controller.disableShortcut(kind) }
            }
            keys(of: kind, shortcut)
        }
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
        _ id: KeyAction.ID,
        _ shortcuts: [[String]],
        joinedBy word: String? = nil,
        _ shown: Set<KeyAction.ID>,
        isLast: Bool = false
    ) -> some View {
        line(id, isShown: shown.contains(id)) {
            ForEach(Array(shortcuts.enumerated()), id: \.offset) { index, keys in
                if index > 0, let word {
                    Text(word).foregroundStyle(.secondary)
                }
                KeyCaps(keys: keys)
            }
        }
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
