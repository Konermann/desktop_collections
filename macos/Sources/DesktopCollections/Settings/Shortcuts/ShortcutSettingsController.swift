import SwiftUI

/// Changes the shortcuts and tells the page "Shortcuts" about them.
final class ShortcutSettingsController: ObservableObject {
    private unowned let app: AppCoordinator
    @Published private(set) var shortcuts: [ShortcutKind: KeyboardShortcut] = [:]
    @Published private(set) var recordedKind: ShortcutKind? {
        didSet { keyboard.isRecording = recordedKind != nil }
    }
    let keyboard = KeyboardModel()

    init(app: AppCoordinator) {
        self.app = app
    }

    func refresh() {
        shortcuts = Dictionary(uniqueKeysWithValues: ShortcutKind.allCases.compactMap { kind in
            app.settingsService.shortcut(for: kind).map { (kind, $0) }
        })
        keyboard.setShortcuts(shortcuts)
    }

    func isStandard(_ kind: ShortcutKind) -> Bool {
        shortcuts[kind] == app.settingsService.defaultShortcut(for: kind)
    }

    /// All shortcuts are off while somebody chooses a new one, because the keys could already have a meaning.
    func setRecording(_ isRecording: Bool, _ kind: ShortcutKind) {
        if isRecording {
            recordedKind = kind
            app.hotKeyCoordinator.unregisterHotKeys()
        } else if recordedKind == kind {
            recordedKind = nil
            app.hotKeyCoordinator.registerHotKeys()
        }
    }

    func setShortcut(_ shortcut: KeyboardShortcut, for kind: ShortcutKind) {
        change(kind, to: shortcut) {
            try app.settingsService.setShortcut(shortcut, for: kind)
        }
    }

    func resetShortcut(_ kind: ShortcutKind) {
        change(kind, to: app.settingsService.defaultShortcut(for: kind)) {
            try app.settingsService.resetShortcut(for: kind)
        }
    }

    func disableShortcut(_ kind: ShortcutKind) {
        app.settingsService.disableShortcut(kind)
        didChange("\(kind.title): no shortcut.")
    }

    private func change(_ kind: ShortcutKind, to shortcut: KeyboardShortcut, _ change: () throws -> Void) {
        do {
            try change()
            didChange("\(kind.title): \(shortcut.displayName).")
        } catch {
            app.setStatus(conflictMessage(for: shortcut, excluding: kind), isError: true)
        }
    }

    private func didChange(_ message: String) {
        app.saveSettings()
        app.hotKeyCoordinator.registerHotKeys()
        refresh()
        app.logChange(message)
    }

    private func conflictMessage(for shortcut: KeyboardShortcut, excluding kind: ShortcutKind) -> String {
        if DirectCollectionShortcutPolicy.reserves(shortcut) {
            return "\(shortcut.displayName) already opens a collection."
        }
        if let other = app.settingsService.conflictingShortcutKind(for: shortcut, excluding: kind) {
            return "\(shortcut.displayName) already belongs to \"\(other.title)\"."
        }
        return "Each shortcut needs its own keys."
    }
}
