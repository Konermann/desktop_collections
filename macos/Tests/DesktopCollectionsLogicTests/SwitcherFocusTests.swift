import AppKit

private final class Switcher {
    let input = SwitcherInputController()
    var time: TimeInterval = 100
    private(set) var focused = 0
    private(set) var cancelled = 0

    init() {
        input.takesKeysOfOtherApps = false
        input.now = { [unowned self] in time }
        input.install(
            handleKey: { _ in true },
            handleFlags: { _ in },
            recordMouseMovement: { _ in },
            takeFocus: { [unowned self] in focused += 1 },
            cancel: { [unowned self] in cancelled += 1 }
        )
    }

    func loseFocus() {
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
    }

    func changeDesktop() {
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }
}

func testTheSwitcherStaysOpenWhileDesktopsFollow() throws {
    let switcher = Switcher()
    defer { switcher.input.removeMonitors() }
    switcher.input.desktopsWillChange()
    switcher.time += 0.3
    switcher.changeDesktop()
    switcher.time += 0.3
    switcher.loseFocus()
    try expect(switcher.cancelled == 0, "macOS took the focus, not the user")
    try expect(switcher.focused == 2, "the next key belongs to the switcher again")

    // The next step begins before the last one has settled.
    switcher.input.desktopsWillChange()
    switcher.time += 1.5
    switcher.loseFocus()
    try expect(switcher.cancelled == 0 && switcher.focused == 3, "a busy Mac takes longer")
    switcher.changeDesktop()

    switcher.time += 1
    switcher.loseFocus()
    try expect(switcher.cancelled == 1, "later, somebody has chosen another app")
}

func testTheSwitcherClosesWhenAnotherAppGetsTheFocus() throws {
    let switcher = Switcher()
    switcher.changeDesktop()
    switcher.loseFocus()
    try expect(switcher.cancelled == 1 && switcher.focused == 0, "the desktops do not follow")
    switcher.input.removeMonitors()
    switcher.input.desktopsWillChange()
    switcher.loseFocus()
    try expect(switcher.cancelled == 1 && switcher.focused == 0, "a closed switcher listens to nothing")
}

func testTheSwitcherTakesKeysButNoneForTheDesktops() throws {
    var keys: [UInt16] = [], flags = 0
    let tap = SwitcherKeyTap(
        handleKey: { event in
            keys.append(event.keyCode)
            return event.keyCode == 125
        },
        handleFlags: { _ in flags += 1 }
    )
    func event(_ keyCode: CGKeyCode, marker: Int64 = 0) throws -> CGEvent {
        let event = try require(
            CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
            "expected a keyboard event"
        )
        event.setIntegerValueField(.eventSourceUserData, value: marker)
        return event
    }

    let down = try event(125), other = try event(0), option = try event(58)
    let desktop = try event(19, marker: SpaceSwitcher.syntheticDesktopShortcutEventMarker)
    try expect(tap.handle(type: .keyDown, event: down) == nil, "no other app should get the key as well")
    try expect(tap.handle(type: .keyDown, event: other) != nil, "the switcher had no use for it")
    try expect(tap.handle(type: .keyDown, event: desktop) != nil, "this key changes the desktop")
    try expect(tap.handle(type: .flagsChanged, event: option) != nil, "apps have to know which keys are held")
    try expect(keys == [125, 0] && flags == 1, "got \(keys) and \(flags)")
}
