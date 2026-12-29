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
    /// Only the lines follow it, so that the others stay as they are.
    let keyboard: KeyboardModel

    var body: some View {
        SettingsPage {
            SettingsSection("Everywhere", note: "Click a shortcut to change it.") {
                SettingsBox {
                    row(.windowSwitcher)
                    row(.next)
                    row(.previous)
                    fixedRow(.collections, [["⌃", "⌥", "1"], ["⌃", "⌥", "0"]], joinedBy: "to")
                    row(.restore)
                    row(.show, isLast: true)
                }
            }
            SettingsSection("In the switcher", note: "These keys are always the same.") {
                SettingsBox {
                    fixedRow(.select, [["Tab"], ["←"], ["→"]])
                    fixedRow(.browse, [["↑"], ["↓"]])
                    fixedRow(.quickAccess, [["⌘ Command"]])
                    fixedRow(.search, [["Any letter"]])
                    fixedRow(.open, [["Return"]])
                    fixedRow(.close, [["Esc"]], isLast: true)
                }
            }
        }
    }

    // MARK: Shortcuts that can change

    @ViewBuilder
    private func row(_ kind: ShortcutKind, isLast: Bool = false) -> some View {
        let shortcut = controller.shortcuts[kind]
        ShortcutLine(id: .shortcut(kind), keyboard: keyboard) {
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
        .buttonStyle(.livelySymbol)
        .help(title)
        .accessibilityLabel(title)
    }

    // MARK: Fixed keys

    @ViewBuilder
    private func fixedRow(
        _ id: KeyAction.ID,
        _ shortcuts: [[String]],
        joinedBy word: String? = nil,
        isLast: Bool = false
    ) -> some View {
        ShortcutLine(id: id, keyboard: keyboard) {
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

/// Lights up its keys on the keyboard, and is lit while they are.
private struct ShortcutLine<Control: View>: View {
    let id: KeyAction.ID
    let keyboard: KeyboardModel
    @ViewBuilder var control: Control
    @State private var isLit = false

    var body: some View {
        SettingsRow(title: id.title) { control }
            .frame(minHeight: 50)
            .background {
                RowLook(strength: 0.12)
                    .opacity(isLit ? 1 : 0)
                    .animation(Motion.follow(.highlight), value: isLit)
            }
            .contentShape(Rectangle())
            .onHoverAtRest { isPointedAt in
                if isPointedAt {
                    keyboard.pointedAction = id
                } else if keyboard.pointedAction == id {
                    keyboard.pointedAction = nil
                }
            }
            .onReceive(keyboard.$litActions) { isLit = $0.contains(id) }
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
