import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
func installHotKeyMonitors() {
    installHotKeyEventHandler()
    registerHotKeys()
}

func removeHotKeyMonitors() {
    hideWindowSwitcher(restoreFocus: false)
    unregisterHotKeys()

    if let hotKeyEventHandler {
        RemoveEventHandler(hotKeyEventHandler)
        self.hotKeyEventHandler = nil
    }
}

func installHotKeyEventHandler() {
    guard hotKeyEventHandler == nil else {
        return
    }

    var eventSpec = EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard),
        eventKind: UInt32(kEventHotKeyPressed)
    )
    let userData = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
    let status = InstallEventHandler(
        GetApplicationEventTarget(),
        Self.hotKeyCallback,
        1,
        &eventSpec,
        userData,
        &hotKeyEventHandler
    )

    if status != noErr {
        setStatus("Could not install global shortcut handler: \(status).", isError: true)
    }
}

func registerHotKeys() {
    unregisterHotKeys()

    let previousStatus = registerHotKey(
        currentPreviousShortcut,
        id: Self.previousHotKeyID,
        storage: &previousHotKey
    )
    let nextStatus = registerHotKey(
        currentNextShortcut,
        id: Self.nextHotKeyID,
        storage: &nextHotKey
    )
    let showStatus = registerHotKey(
        currentShowShortcut,
        id: Self.showHotKeyID,
        storage: &showHotKey
    )
    let restoreStatus = registerHotKey(
        currentRestoreShortcut,
        id: Self.restoreHotKeyID,
        storage: &restoreHotKey
    )
    let switcherStatus = registerHotKey(
        currentWindowSwitcherShortcut,
        id: Self.windowSwitcherHotKeyID,
        storage: &windowSwitcherHotKey
    )

    if previousStatus != noErr || nextStatus != noErr || showStatus != noErr || restoreStatus != noErr || switcherStatus != noErr {
        setStatus("Could not register one or more shortcuts. Try a different key combination.", isError: true)
    }
}

func unregisterHotKeys() {
    if let previousHotKey {
        UnregisterEventHotKey(previousHotKey)
        self.previousHotKey = nil
    }

    if let nextHotKey {
        UnregisterEventHotKey(nextHotKey)
        self.nextHotKey = nil
    }

    if let showHotKey {
        UnregisterEventHotKey(showHotKey)
        self.showHotKey = nil
    }

    if let restoreHotKey {
        UnregisterEventHotKey(restoreHotKey)
        self.restoreHotKey = nil
    }

    if let windowSwitcherHotKey {
        UnregisterEventHotKey(windowSwitcherHotKey)
        self.windowSwitcherHotKey = nil
    }
}

func registerHotKey(_ shortcut: KeyboardShortcut, id: UInt32, storage: inout EventHotKeyRef?) -> OSStatus {
    let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: id)
    return RegisterEventHotKey(
        UInt32(shortcut.keyCode),
        shortcut.carbonModifierFlags,
        hotKeyID,
        GetApplicationEventTarget(),
        0,
        &storage
    )
}

func handleRegisteredHotKey(id: UInt32) {
    guard !isEditingShortcut else {
        return
    }

    guard let hotKey = RegisteredHotKey(rawValue: id) else {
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
        previousShortcutField,
        nextShortcutField,
        showShortcutField,
        restoreShortcutField,
        windowSwitcherShortcutField,
        nativeCommandTabShortcutField
    ]
    return shortcutFields.contains { field in
        guard let field else {
            return false
        }
        return firstResponder === field || firstResponder === field.currentEditor()
    }
}

}
