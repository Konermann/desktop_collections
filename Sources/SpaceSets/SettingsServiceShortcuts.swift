import Foundation

enum ShortcutKind {
    case previous
    case next
    case show
    case restore
    case windowSwitcher
    case nativeCommandTab

    var participatesInConflictChecks: Bool {
        self != .nativeCommandTab
    }
}

extension SettingsService {
    func setShortcut(_ shortcut: KeyboardShortcut, for kind: ShortcutKind) throws {
        if kind.participatesInConflictChecks,
           activeShortcuts(excluding: kind).contains(shortcut) {
            throw SettingsMutationError.duplicateShortcut
        }

        switch kind {
        case .previous:
            current.previousShortcut = shortcut
        case .next:
            current.nextShortcut = shortcut
        case .show:
            current.showShortcut = shortcut
        case .restore:
            current.restoreShortcut = shortcut
        case .windowSwitcher:
            current.windowSwitcherShortcut = shortcut
        case .nativeCommandTab:
            current.nativeCommandTabShortcut = shortcut
        }
    }

    func activeShortcuts(excluding excludedKind: ShortcutKind? = nil) -> [KeyboardShortcut] {
        [
            (.previous, current.previousShortcut ?? .defaultPrevious),
            (.next, current.nextShortcut ?? .defaultNext),
            (.show, current.showShortcut ?? .defaultShow),
            (.restore, current.restoreShortcut ?? .defaultRestore),
            (.windowSwitcher, current.windowSwitcherShortcut ?? .defaultWindowSwitcher)
        ].compactMap { kind, shortcut in
            kind == excludedKind ? nil : shortcut
        }
    }
}
