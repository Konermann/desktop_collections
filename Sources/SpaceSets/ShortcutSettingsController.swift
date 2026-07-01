import AppKit
import Foundation

final class ShortcutSettingsController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func setShortcut(_ shortcut: KeyboardShortcut, forPrevious: Bool) -> Bool {
        let kind: ShortcutKind = forPrevious ? .previous : .next
        do {
            try app.settingsService.setShortcut(shortcut, for: kind)
        } catch SettingsMutationError.duplicateShortcut {
            refreshShortcutFields()
            app.setStatus("Each shortcut must use a different key combination.", isError: true)
            return false
        } catch {
            refreshShortcutFields()
            app.setStatus("Could not set shortcut.", isError: true)
            return false
        }

        if forPrevious {
            app.setStatus("Previous shortcut set to \(shortcut.displayName).")
        } else {
            app.setStatus("Next shortcut set to \(shortcut.displayName).")
        }

        app.saveSettings()
        return true
    }

    func setShowShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        do {
            try app.settingsService.setShortcut(shortcut, for: .show)
        } catch SettingsMutationError.duplicateShortcut {
            refreshShortcutFields()
            app.setStatus("Each shortcut must use a different key combination.", isError: true)
            return false
        } catch {
            refreshShortcutFields()
            app.setStatus("Could not set shortcut.", isError: true)
            return false
        }

        app.saveSettings()
        app.setStatus("Show App shortcut set to \(shortcut.displayName).")
        return true
    }

    func setRestoreShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        do {
            try app.settingsService.setShortcut(shortcut, for: .restore)
        } catch SettingsMutationError.duplicateShortcut {
            refreshShortcutFields()
            app.setStatus("Each active shortcut must use a different key combination.", isError: true)
            return false
        } catch {
            refreshShortcutFields()
            app.setStatus("Could not set shortcut.", isError: true)
            return false
        }

        app.saveSettings()
        app.setStatus("Restore shortcut set to \(shortcut.displayName).")
        return true
    }

    func setWindowSwitcherShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        do {
            try app.settingsService.setShortcut(shortcut, for: .windowSwitcher)
        } catch SettingsMutationError.duplicateShortcut {
            refreshShortcutFields()
            app.setStatus("Each active shortcut must use a different key combination.", isError: true)
            return false
        } catch {
            refreshShortcutFields()
            app.setStatus("Could not set shortcut.", isError: true)
            return false
        }

        app.saveSettings()
        app.setStatus("Window Switcher shortcut set to \(shortcut.displayName).")
        return true
    }

    func setNativeCommandTabShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        try? app.settingsService.setShortcut(shortcut, for: .nativeCommandTab)
        app.saveSettings()
        app.setStatus("Old Cmd+Tab shortcut saved as \(shortcut.displayName). It is not active yet.")
        return true
    }

    func activeShortcuts(excluding excludedShortcut: KeyboardShortcut) -> [KeyboardShortcut] {
        app.settingsService.activeShortcuts().filter { $0 != excludedShortcut }
    }

    func refreshShortcutFields() {
        guard app.settingsUI.previousShortcutField != nil,
              app.settingsUI.nextShortcutField != nil,
              app.settingsUI.showShortcutField != nil,
              app.settingsUI.restoreShortcutField != nil,
              app.settingsUI.windowSwitcherShortcutField != nil,
              app.settingsUI.nativeCommandTabShortcutField != nil else {
            return
        }

        app.settingsUI.previousShortcutField.setShortcut(app.hotKeyCoordinator.currentPreviousShortcut)
        app.settingsUI.nextShortcutField.setShortcut(app.hotKeyCoordinator.currentNextShortcut)
        app.settingsUI.showShortcutField.setShortcut(app.hotKeyCoordinator.currentShowShortcut)
        app.settingsUI.restoreShortcutField.setShortcut(app.hotKeyCoordinator.currentRestoreShortcut)
        app.settingsUI.windowSwitcherShortcutField.setShortcut(app.hotKeyCoordinator.currentWindowSwitcherShortcut)
        app.settingsUI.nativeCommandTabShortcutField.setShortcut(app.hotKeyCoordinator.currentNativeCommandTabShortcut)
    }

    func makeShortcutsTab() -> NSView {
        let stack = makeTabStack()
        stack.addArrangedSubview(sectionTitle("Shortcuts"))
        stack.addArrangedSubview(makeShortcutSection())
        return makeTabContainer(stack)
    }

    func makeShortcutSection() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7

        let previousRow = horizontalRow()
        app.settingsUI.previousShortcutField = shortcutField()
        app.settingsUI.previousShortcutField.toolTip =
            "Click, then press the shortcut that should switch to the previous collection."
        app.settingsUI.previousShortcutField.onBeginRecording = { [weak self] in
            self?.app.hotKeyCoordinator.unregisterHotKeys()
        }
        app.settingsUI.previousShortcutField.onEndRecording = { [weak self] in
            self?.app.hotKeyCoordinator.registerHotKeys()
            self?.refreshShortcutFields()
        }
        app.settingsUI.previousShortcutField.onShortcutChanged = { [weak self] shortcut in
            self?.setShortcut(shortcut, forPrevious: true) ?? false
        }
        previousRow.addArrangedSubview(formLabel("Previous"))
        previousRow.addArrangedSubview(app.settingsUI.previousShortcutField)
        stack.addArrangedSubview(previousRow)

        let nextRow = horizontalRow()
        app.settingsUI.nextShortcutField = shortcutField()
        app.settingsUI.nextShortcutField.toolTip =
            "Click, then press the shortcut that should switch to the next collection."
        app.settingsUI.nextShortcutField.onBeginRecording = { [weak self] in
            self?.app.hotKeyCoordinator.unregisterHotKeys()
        }
        app.settingsUI.nextShortcutField.onEndRecording = { [weak self] in
            self?.app.hotKeyCoordinator.registerHotKeys()
            self?.refreshShortcutFields()
        }
        app.settingsUI.nextShortcutField.onShortcutChanged = { [weak self] shortcut in
            self?.setShortcut(shortcut, forPrevious: false) ?? false
        }
        nextRow.addArrangedSubview(formLabel("Next"))
        nextRow.addArrangedSubview(app.settingsUI.nextShortcutField)
        stack.addArrangedSubview(nextRow)

        let showRow = horizontalRow()
        app.settingsUI.showShortcutField = shortcutField()
        app.settingsUI.showShortcutField.toolTip =
            "Click, then press the shortcut that should show or hide the SpaceSets window."
        app.settingsUI.showShortcutField.onBeginRecording = { [weak self] in
            self?.app.hotKeyCoordinator.unregisterHotKeys()
        }
        app.settingsUI.showShortcutField.onEndRecording = { [weak self] in
            self?.app.hotKeyCoordinator.registerHotKeys()
            self?.refreshShortcutFields()
        }
        app.settingsUI.showShortcutField.onShortcutChanged = { [weak self] shortcut in
            self?.setShowShortcut(shortcut) ?? false
        }
        showRow.addArrangedSubview(formLabel("Show App"))
        showRow.addArrangedSubview(app.settingsUI.showShortcutField)
        stack.addArrangedSubview(showRow)

        let restoreRow = horizontalRow()
        app.settingsUI.restoreShortcutField = shortcutField()
        app.settingsUI.restoreShortcutField.toolTip =
            "Click, then press the shortcut that should restore the selected collection's assigned desktops."
        app.settingsUI.restoreShortcutField.onBeginRecording = { [weak self] in
            self?.app.hotKeyCoordinator.unregisterHotKeys()
        }
        app.settingsUI.restoreShortcutField.onEndRecording = { [weak self] in
            self?.app.hotKeyCoordinator.registerHotKeys()
            self?.refreshShortcutFields()
        }
        app.settingsUI.restoreShortcutField.onShortcutChanged = { [weak self] shortcut in
            self?.setRestoreShortcut(shortcut) ?? false
        }
        restoreRow.addArrangedSubview(formLabel("Restore"))
        restoreRow.addArrangedSubview(app.settingsUI.restoreShortcutField)
        stack.addArrangedSubview(restoreRow)

        let switcherRow = horizontalRow()
        app.settingsUI.windowSwitcherShortcutField = shortcutField()
        app.settingsUI.windowSwitcherShortcutField.toolTip =
            "Click, then press the shortcut that should open the SpaceSets window switcher."
        app.settingsUI.windowSwitcherShortcutField.onBeginRecording = { [weak self] in
            self?.app.hotKeyCoordinator.unregisterHotKeys()
        }
        app.settingsUI.windowSwitcherShortcutField.onEndRecording = { [weak self] in
            self?.app.hotKeyCoordinator.registerHotKeys()
            self?.refreshShortcutFields()
        }
        app.settingsUI.windowSwitcherShortcutField.onShortcutChanged = { [weak self] shortcut in
            self?.setWindowSwitcherShortcut(shortcut) ?? false
        }
        switcherRow.addArrangedSubview(formLabel("Switcher"))
        switcherRow.addArrangedSubview(app.settingsUI.windowSwitcherShortcutField)
        stack.addArrangedSubview(switcherRow)

        let nativeRow = horizontalRow()
        app.settingsUI.nativeCommandTabShortcutField = shortcutField()
        app.settingsUI.nativeCommandTabShortcutField.toolTip =
            "Stored for a future native Cmd+Tab replacement. This shortcut is configurable but not active yet."
        app.settingsUI.nativeCommandTabShortcutField.onBeginRecording = { [weak self] in
            self?.app.hotKeyCoordinator.unregisterHotKeys()
        }
        app.settingsUI.nativeCommandTabShortcutField.onEndRecording = { [weak self] in
            self?.app.hotKeyCoordinator.registerHotKeys()
            self?.refreshShortcutFields()
        }
        app.settingsUI.nativeCommandTabShortcutField.onShortcutChanged = { [weak self] shortcut in
            self?.setNativeCommandTabShortcut(shortcut) ?? false
        }
        nativeRow.addArrangedSubview(formLabel("Old Cmd+Tab"))
        nativeRow.addArrangedSubview(app.settingsUI.nativeCommandTabShortcutField)
        stack.addArrangedSubview(nativeRow)

        return stack
    }
}
