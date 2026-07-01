import AppKit
import Foundation

extension AppCoordinator {
func setShortcut(_ shortcut: KeyboardShortcut, forPrevious: Bool) -> Bool {
    let kind: ShortcutKind = forPrevious ? .previous : .next
    do {
        try settingsService.setShortcut(shortcut, for: kind)
    } catch SettingsMutationError.duplicateShortcut {
        refreshShortcutFields()
        setStatus("Each shortcut must use a different key combination.", isError: true)
        return false
    } catch {
        refreshShortcutFields()
        setStatus("Could not set shortcut.", isError: true)
        return false
    }

    if forPrevious {
        setStatus("Previous shortcut set to \(shortcut.displayName).")
    } else {
        setStatus("Next shortcut set to \(shortcut.displayName).")
    }

    saveSettings()
    return true
}

func setShowShortcut(_ shortcut: KeyboardShortcut) -> Bool {
    do {
        try settingsService.setShortcut(shortcut, for: .show)
    } catch SettingsMutationError.duplicateShortcut {
        refreshShortcutFields()
        setStatus("Each shortcut must use a different key combination.", isError: true)
        return false
    } catch {
        refreshShortcutFields()
        setStatus("Could not set shortcut.", isError: true)
        return false
    }

    saveSettings()
    setStatus("Show App shortcut set to \(shortcut.displayName).")
    return true
}

func setRestoreShortcut(_ shortcut: KeyboardShortcut) -> Bool {
    do {
        try settingsService.setShortcut(shortcut, for: .restore)
    } catch SettingsMutationError.duplicateShortcut {
        refreshShortcutFields()
        setStatus("Each active shortcut must use a different key combination.", isError: true)
        return false
    } catch {
        refreshShortcutFields()
        setStatus("Could not set shortcut.", isError: true)
        return false
    }

    saveSettings()
    setStatus("Restore shortcut set to \(shortcut.displayName).")
    return true
}

func setWindowSwitcherShortcut(_ shortcut: KeyboardShortcut) -> Bool {
    do {
        try settingsService.setShortcut(shortcut, for: .windowSwitcher)
    } catch SettingsMutationError.duplicateShortcut {
        refreshShortcutFields()
        setStatus("Each active shortcut must use a different key combination.", isError: true)
        return false
    } catch {
        refreshShortcutFields()
        setStatus("Could not set shortcut.", isError: true)
        return false
    }

    saveSettings()
    setStatus("Window Switcher shortcut set to \(shortcut.displayName).")
    return true
}

func setNativeCommandTabShortcut(_ shortcut: KeyboardShortcut) -> Bool {
    try? settingsService.setShortcut(shortcut, for: .nativeCommandTab)
    saveSettings()
    setStatus("Old Cmd+Tab shortcut saved as \(shortcut.displayName). It is not active yet.")
    return true
}

func activeShortcuts(excluding excludedShortcut: KeyboardShortcut) -> [KeyboardShortcut] {
    settingsService.activeShortcuts().filter { $0 != excludedShortcut }
}

func refreshShortcutFields() {
    guard settingsUI.previousShortcutField != nil,
          settingsUI.nextShortcutField != nil,
          settingsUI.showShortcutField != nil,
          settingsUI.restoreShortcutField != nil,
          settingsUI.windowSwitcherShortcutField != nil,
          settingsUI.nativeCommandTabShortcutField != nil else {
        return
    }

    settingsUI.previousShortcutField.setShortcut(hotKeyCoordinator.currentPreviousShortcut)
    settingsUI.nextShortcutField.setShortcut(hotKeyCoordinator.currentNextShortcut)
    settingsUI.showShortcutField.setShortcut(hotKeyCoordinator.currentShowShortcut)
    settingsUI.restoreShortcutField.setShortcut(hotKeyCoordinator.currentRestoreShortcut)
    settingsUI.windowSwitcherShortcutField.setShortcut(hotKeyCoordinator.currentWindowSwitcherShortcut)
    settingsUI.nativeCommandTabShortcutField.setShortcut(hotKeyCoordinator.currentNativeCommandTabShortcut)
}

}
