import AppKit
import Foundation

final class HotKeyCoordinator {
    private unowned let app: AppCoordinator
    private lazy var hotKeyManager = HotKeyManager { [weak self] hotKey in
        self?.handleRegisteredHotKey(hotKey)
    }
    private lazy var directCollectionHotKeyMonitor = DirectCollectionHotKeyMonitor(
        collectionCount: { [weak self] in
            guard let self,
                  !self.app.sessionLifecycleController.isSessionLocked else {
                return 0
            }
            return self.isEditingShortcut ? 0 : self.app.settings.configurations.count
        },
        dispatch: { [weak self] collectionIndex in
            guard let self else {
                return
            }
            desktopCollectionsDebugLog(
                "direct collection shortcut number=\(collectionIndex + 1)",
                category: "HotKeys"
            )
            self.app.collectionActionsController.selectCollection(at: collectionIndex)
        }
    )

    init(app: AppCoordinator) {
        self.app = app
    }

    func installHotKeyMonitors() {
        let installedRegisteredHotKeys = hotKeyManager.install(shortcuts: currentHotKeyShortcutSet)
        let installedDirectCollectionHotKeys = directCollectionHotKeyMonitor.install()
        if !installedRegisteredHotKeys || !installedDirectCollectionHotKeys {
            app.setStatus("Could not install global shortcut handler. Try restarting Desktop Collections.", isError: true)
        }
    }

    func removeHotKeyMonitors() {
        app.switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: false)
        directCollectionHotKeyMonitor.remove()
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
        guard !isEditingShortcut,
              !app.sessionLifecycleController.isSessionLocked else {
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
            app.toggleDesktopCollectionsWindow()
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

    var currentPreviousShortcut: KeyboardShortcut? {
        app.settingsService.shortcut(for: .previous)
    }

    var currentNextShortcut: KeyboardShortcut? {
        app.settingsService.shortcut(for: .next)
    }

    var currentShowShortcut: KeyboardShortcut? {
        app.settingsService.shortcut(for: .show)
    }

    var currentRestoreShortcut: KeyboardShortcut? {
        app.settingsService.shortcut(for: .restore)
    }

    var currentWindowSwitcherShortcut: KeyboardShortcut? {
        app.settingsService.shortcut(for: .windowSwitcher)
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
            app.settingsUI.windowSwitcherShortcutField
        ]
        return shortcutFields.contains { field in
            guard let field else {
                return false
            }
            return firstResponder === field || firstResponder === field.currentEditor()
        }
    }
}
