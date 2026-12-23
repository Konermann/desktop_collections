import AppKit
import CoreGraphics
import Foundation

func testDirectCollectionShortcutNumbers() throws {
    try expect(
        DirectCollectionShortcutPolicy.collectionIndex(keyCode: 18, collectionCount: 10) == 0,
        "Control+Option+1 should select Collection 1"
    )
    try expect(
        DirectCollectionShortcutPolicy.collectionIndex(keyCode: 25, collectionCount: 10) == 8,
        "Control+Option+9 should select Collection 9"
    )
    try expect(
        DirectCollectionShortcutPolicy.collectionIndex(keyCode: 29, collectionCount: 10) == 9,
        "Control+Option+0 should select Collection 10"
    )
    try expect(
        DirectCollectionShortcutPolicy.collectionIndex(keyCode: 20, collectionCount: 2) == nil,
        "shortcuts without a matching collection should remain available to macOS"
    )
    try expect(
        DirectCollectionShortcutPolicy.action(
            keyCode: 18,
            collectionCount: 3,
            isKeyDown: true,
            isRepeat: false
        ) == .activate(0),
        "a physical Control+Option+1 key-down should activate Collection 1"
    )
    try expect(
        DirectCollectionShortcutPolicy.action(
            keyCode: 18,
            collectionCount: 3,
            isKeyDown: false,
            isRepeat: false
        ) == .consume,
        "the matching physical key-up should not leak to Mission Control"
    )
}

func testCollectionShortcutsLetOtherKeysPass() throws {
    let monitor = DirectCollectionHotKeyMonitor(collectionCount: { 3 }, dispatch: { _ in })
    func event(_ keyCode: CGKeyCode, _ flags: CGEventFlags) throws -> CGEvent {
        let event = try require(
            CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
            "expected a keyboard event"
        )
        event.flags = flags
        return event
    }

    let desktopSwitch = try event(18, [.maskControl, .maskAlternate])
    desktopSwitch.setIntegerValueField(
        .eventSourceUserData,
        value: SpaceSwitcher.syntheticDesktopShortcutEventMarker
    )
    try expect(
        monitor.handle(type: .keyDown, event: desktopSwitch) != nil,
        "Control+Option+1 sent by the app itself means Desktop 11 and must reach Mission Control"
    )
    // These would hang here if they asked the main thread, which must not happen for normal typing.
    let plainDigit = try event(18, [])
    let otherKey = try event(0, [.maskControl, .maskAlternate])
    try expect(monitor.handle(type: .keyDown, event: plainDigit) != nil, "typing a digit should pass")
    try expect(monitor.handle(type: .keyDown, event: otherKey) != nil, "Control+Option+A should pass")
}

func testSettingsShortcutConflictsUsePhysicalKeysAndReserveCollectionChords() throws {
    let configuration = DesktopConfiguration(id: UUID(), name: "One", assignments: [:])
    let service = SettingsService()
    service.current = AppSettings(selectedConfigurationID: configuration.id, configurations: [configuration])

    let relabeledDuplicate = KeyboardShortcut(
        keyCode: KeyboardShortcut.defaultNext.keyCode,
        modifierRawValue: KeyboardShortcut.defaultNext.modifierRawValue,
        keyName: "Relabeled Right Arrow"
    )
    do {
        try service.setShortcut(relabeledDuplicate, for: .previous)
        throw TestFailure(description: "the same physical shortcut should conflict regardless of its display label")
    } catch SettingsMutationError.duplicateShortcut {
    }

    let directCollectionShortcut = KeyboardShortcut(
        keyCode: 18,
        modifierRawValue: KeyboardShortcut.defaultPrevious.modifierRawValue,
        keyName: "1"
    )
    do {
        try service.setShortcut(directCollectionShortcut, for: .show)
        throw TestFailure(description: "an active direct-collection chord should remain reserved")
    } catch SettingsMutationError.duplicateShortcut {
    }

    let shiftedDigitShortcut = KeyboardShortcut(
        keyCode: 19,
        modifierRawValue: KeyboardShortcut.defaultPrevious.modifierRawValue | NSEvent.ModifierFlags.shift.rawValue,
        keyName: "@"
    )
    try service.setShortcut(shiftedDigitShortcut, for: .show)
    try expect(
        service.shortcut(for: .show)?.conflicts(with: shiftedDigitShortcut) == true,
        "a digit chord with additional modifiers should remain configurable"
    )
}

func testSettingsShortcutResetConflictIdentificationAndNamedKeys() throws {
    let configuration = DesktopConfiguration(id: UUID(), name: "One", assignments: [:])
    let service = SettingsService()
    service.current = AppSettings(selectedConfigurationID: configuration.id, configurations: [configuration])

    try expect(
        service.conflictingShortcutKind(for: .defaultNext, excluding: .previous) == .next,
        "conflict lookup should report the specific conflicting shortcut action"
    )
    try expect(
        service.conflictingShortcutKind(for: .defaultNext, excluding: .next) == nil,
        "conflict lookup should ignore the excluded shortcut kind"
    )

    service.disableShortcut(.next)
    try expect(
        service.conflictingShortcutKind(for: .defaultNext, excluding: .previous) == nil,
        "disabled shortcuts should not report conflicts"
    )
    try service.resetShortcut(for: .next)
    try expect(
        service.shortcut(for: .next) == .defaultNext,
        "resetShortcut should restore and re-enable the default shortcut"
    )

    let customShortcut = KeyboardShortcut(
        keyCode: 12,
        modifierRawValue: KeyboardShortcut.defaultShow.modifierRawValue,
        keyName: "Q"
    )
    try service.setShortcut(customShortcut, for: .show)
    try service.setShortcut(.defaultShow, for: .restore)
    do {
        try service.resetShortcut(for: .show)
        throw TestFailure(description: "resetShortcut should fail if another action owns that default chord")
    } catch SettingsMutationError.duplicateShortcut {
    }

    try expect(KeyboardShortcut.namedKeyName(for: 36) == "Return", "keyCode 36 should map to Return")
    try expect(KeyboardShortcut.namedKeyName(for: 49) == "Space", "keyCode 49 should map to Space")
    try expect(KeyboardShortcut.namedKeyName(for: 51) == "Delete", "keyCode 51 should map to Delete")
    try expect(KeyboardShortcut.namedKeyName(for: 117) == "Forward Delete", "keyCode 117 should map to Forward Delete")
    try expect(KeyboardShortcut.namedKeyName(for: 115) == "Home", "keyCode 115 should map to Home")
    try expect(KeyboardShortcut.namedKeyName(for: 119) == "End", "keyCode 119 should map to End")
    try expect(KeyboardShortcut.namedKeyName(for: 116) == "Page Up", "keyCode 116 should map to Page Up")
    try expect(KeyboardShortcut.namedKeyName(for: 121) == "Page Down", "keyCode 121 should map to Page Down")
    try expect(KeyboardShortcut.namedKeyName(for: 122) == "F1", "keyCode 122 should map to F1")
    try expect(KeyboardShortcut.namedKeyName(for: 111) == "F12", "keyCode 111 should map to F12")
    try expect(KeyboardShortcut.namedKeyName(for: 90) == "F20", "keyCode 90 should map to F20")
}

func testShortcutMonitorDoesNotWaitForABusyMainThread() throws {
    var selected: Int?
    let monitor = DirectCollectionHotKeyMonitor(collectionCount: { 3 }, dispatch: { selected = $0 })
    let event = try require(CGEvent(keyboardEventSource: nil, virtualKey: 19, keyDown: true), "expected a key event")
    event.flags = [.maskControl, .maskAlternate]
    let handled = DispatchSemaphore(value: 0)
    let press = {
        Thread.detachNewThread {
            _ = monitor.handle(type: .keyDown, event: event)
            handled.signal()
        }
    }

    press()
    // Waits on the main thread, which therefore cannot answer the monitor.
    try expect(handled.wait(timeout: .now() + 2) == .success, "a busy main thread must not block typing")

    press()
    let deadline = Date().addingTimeInterval(2)
    while selected == nil, Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    try expect(selected == 1, "Control+Option+2 must select the second collection")
}
