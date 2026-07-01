import AppKit
import Foundation

extension AppDelegate {
    func installHotKeyMonitors() {
        if !hotKeyManager.install(shortcuts: currentHotKeyShortcutSet) {
            setStatus("Could not install global shortcut handler. Try restarting SpaceSets.", isError: true)
        }
    }

    func removeHotKeyMonitors() {
        hideWindowSwitcher(restoreFocus: false)
        hotKeyManager.remove()
    }

    func registerHotKeys() {
        if !hotKeyManager.register(shortcuts: currentHotKeyShortcutSet) {
            setStatus("Could not register one or more shortcuts. Try a different key combination.", isError: true)
        }
    }

    func unregisterHotKeys() {
        hotKeyManager.unregister()
    }

    func handleRegisteredHotKey(_ hotKey: RegisteredHotKey) {
        guard !isEditingShortcut else {
            return
        }

        dispatch(hotKey)
    }

    func dispatch(_ hotKey: RegisteredHotKey) {
        switch hotKey {
        case .previousCollection:
            cycleCollection(delta: -1)
        case .nextCollection:
            cycleCollection(delta: 1)
        case .showWindow:
            toggleSpaceSetsWindow()
        case .restoreCollection:
            restoreCurrentCollection()
        case .windowSwitcher:
            suppressSwitcherShortcutKeyUntil = ProcessInfo.processInfo.systemUptime + 0.06
            showOrAdvanceWindowSwitcher()
        }
    }

    var currentHotKeyShortcutSet: HotKeyShortcutSet {
        HotKeyShortcutSet(
            previous: currentPreviousShortcut,
            next: currentNextShortcut,
            show: currentShowShortcut,
            restore: currentRestoreShortcut,
            windowSwitcher: currentWindowSwitcherShortcut
        )
    }

    var currentPreviousShortcut: KeyboardShortcut {
        settings.previousShortcut ?? .defaultPrevious
    }

    var currentNextShortcut: KeyboardShortcut {
        settings.nextShortcut ?? .defaultNext
    }

    var currentShowShortcut: KeyboardShortcut {
        settings.showShortcut ?? .defaultShow
    }

    var currentRestoreShortcut: KeyboardShortcut {
        settings.restoreShortcut ?? .defaultRestore
    }

    var currentWindowSwitcherShortcut: KeyboardShortcut {
        settings.windowSwitcherShortcut ?? .defaultWindowSwitcher
    }

    var currentNativeCommandTabShortcut: KeyboardShortcut {
        settings.nativeCommandTabShortcut ?? .defaultNativeCommandTab
    }

    var isEditingShortcut: Bool {
        guard let firstResponder = window?.firstResponder else {
            return false
        }

        let shortcutFields: [ShortcutField?] = [
            settingsUI.previousShortcutField,
            settingsUI.nextShortcutField,
            settingsUI.showShortcutField,
            settingsUI.restoreShortcutField,
            settingsUI.windowSwitcherShortcutField,
            settingsUI.nativeCommandTabShortcutField
        ]
        return shortcutFields.contains { field in
            guard let field else {
                return false
            }
            return firstResponder === field || firstResponder === field.currentEditor()
        }
    }
}
