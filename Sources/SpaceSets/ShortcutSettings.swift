import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
func setShortcut(_ shortcut: KeyboardShortcut, forPrevious: Bool) -> Bool {
    if forPrevious && activeShortcuts(excluding: currentPreviousShortcut).contains(shortcut) {
        refreshShortcutFields()
        setStatus("Each shortcut must use a different key combination.", isError: true)
        return false
    }

    if !forPrevious && activeShortcuts(excluding: currentNextShortcut).contains(shortcut) {
        refreshShortcutFields()
        setStatus("Each shortcut must use a different key combination.", isError: true)
        return false
    }

    if forPrevious {
        settings.previousShortcut = shortcut
        setStatus("Previous shortcut set to \(shortcut.displayName).")
    } else {
        settings.nextShortcut = shortcut
        setStatus("Next shortcut set to \(shortcut.displayName).")
    }

    store.save(settings)
    return true
}

func setShowShortcut(_ shortcut: KeyboardShortcut) -> Bool {
    guard !activeShortcuts(excluding: currentShowShortcut).contains(shortcut) else {
        refreshShortcutFields()
        setStatus("Each shortcut must use a different key combination.", isError: true)
        return false
    }

    settings.showShortcut = shortcut
    store.save(settings)
    setStatus("Show App shortcut set to \(shortcut.displayName).")
    return true
}

func setRestoreShortcut(_ shortcut: KeyboardShortcut) -> Bool {
    guard !activeShortcuts(excluding: currentRestoreShortcut).contains(shortcut) else {
        refreshShortcutFields()
        setStatus("Each active shortcut must use a different key combination.", isError: true)
        return false
    }

    settings.restoreShortcut = shortcut
    store.save(settings)
    setStatus("Restore shortcut set to \(shortcut.displayName).")
    return true
}

func setWindowSwitcherShortcut(_ shortcut: KeyboardShortcut) -> Bool {
    guard !activeShortcuts(excluding: currentWindowSwitcherShortcut).contains(shortcut) else {
        refreshShortcutFields()
        setStatus("Each active shortcut must use a different key combination.", isError: true)
        return false
    }

    settings.windowSwitcherShortcut = shortcut
    store.save(settings)
    setStatus("Window Switcher shortcut set to \(shortcut.displayName).")
    return true
}

func setNativeCommandTabShortcut(_ shortcut: KeyboardShortcut) -> Bool {
    settings.nativeCommandTabShortcut = shortcut
    store.save(settings)
    setStatus("Old Cmd+Tab shortcut saved as \(shortcut.displayName). It is not active yet.")
    return true
}

func activeShortcuts(excluding excludedShortcut: KeyboardShortcut) -> [KeyboardShortcut] {
    [
        currentPreviousShortcut,
        currentNextShortcut,
        currentShowShortcut,
        currentRestoreShortcut,
        currentWindowSwitcherShortcut
    ].filter { $0 != excludedShortcut }
}

func refreshShortcutFields() {
    guard previousShortcutField != nil,
          nextShortcutField != nil,
          showShortcutField != nil,
          restoreShortcutField != nil,
          windowSwitcherShortcutField != nil,
          nativeCommandTabShortcutField != nil else {
        return
    }

    previousShortcutField.setShortcut(currentPreviousShortcut)
    nextShortcutField.setShortcut(currentNextShortcut)
    showShortcutField.setShortcut(currentShowShortcut)
    restoreShortcutField.setShortcut(currentRestoreShortcut)
    windowSwitcherShortcutField.setShortcut(currentWindowSwitcherShortcut)
    nativeCommandTabShortcutField.setShortcut(currentNativeCommandTabShortcut)
}

}
