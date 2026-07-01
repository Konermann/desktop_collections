import AppKit
import Foundation

final class HotKeyCoordinator {
    private unowned let app: AppCoordinator
    private lazy var hotKeyManager = HotKeyManager { [weak self] hotKey in
        self?.handleRegisteredHotKey(hotKey)
    }

    init(app: AppCoordinator) {
        self.app = app
    }

    func installHotKeyMonitors() {
        if !hotKeyManager.install(shortcuts: currentHotKeyShortcutSet) {
            app.setStatus("Could not install global shortcut handler. Try restarting SpaceSets.", isError: true)
        }
    }

    func removeHotKeyMonitors() {
        app.switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: false)
        hotKeyManager.remove()
    }

    func registerHotKeys() {
        if !hotKeyManager.register(shortcuts: currentHotKeyShortcutSet) {
            app.setStatus("Could not register one or more shortcuts. Try a different key combination.", isError: true)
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
            app.collectionActionsController.cycleCollection(delta: -1)
        case .nextCollection:
            app.collectionActionsController.cycleCollection(delta: 1)
        case .showWindow:
            app.toggleSpaceSetsWindow()
        case .restoreCollection:
            app.collectionActionsController.restoreCurrentCollection()
        case .windowSwitcher:
            app.switcherCoordinator.suppressShortcutKeyUntil = ProcessInfo.processInfo.systemUptime + 0.06
            app.switcherCoordinator.activationController.showOrAdvanceWindowSwitcher()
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
        app.settings.previousShortcut ?? .defaultPrevious
    }

    var currentNextShortcut: KeyboardShortcut {
        app.settings.nextShortcut ?? .defaultNext
    }

    var currentShowShortcut: KeyboardShortcut {
        app.settings.showShortcut ?? .defaultShow
    }

    var currentRestoreShortcut: KeyboardShortcut {
        app.settings.restoreShortcut ?? .defaultRestore
    }

    var currentWindowSwitcherShortcut: KeyboardShortcut {
        app.settings.windowSwitcherShortcut ?? .defaultWindowSwitcher
    }

    var currentNativeCommandTabShortcut: KeyboardShortcut {
        app.settings.nativeCommandTabShortcut ?? .defaultNativeCommandTab
    }

    var isEditingShortcut: Bool {
        guard let firstResponder = app.window?.firstResponder else {
            return false
        }

        let shortcutFields: [ShortcutField?] = [
            app.settingsUI.previousShortcutField,
            app.settingsUI.nextShortcutField,
            app.settingsUI.showShortcutField,
            app.settingsUI.restoreShortcutField,
            app.settingsUI.windowSwitcherShortcutField,
            app.settingsUI.nativeCommandTabShortcutField
        ]
        return shortcutFields.contains { field in
            guard let field else {
                return false
            }
            return firstResponder === field || firstResponder === field.currentEditor()
        }
    }
}
