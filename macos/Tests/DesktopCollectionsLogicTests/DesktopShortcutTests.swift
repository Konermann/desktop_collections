import AppKit
import Foundation

/// Stands in for the shortcuts of this Mac. All of them are on at first.
final class TestShortcuts: SystemShortcutStore {
    private var shortcuts: [Int: SystemShortcut]
    /// Whether it takes changes, like macOS does today.
    var isWritable = true

    init(desktops: some Sequence<Int> = DesktopShortcuts.desktops) {
        shortcuts = Dictionary(uniqueKeysWithValues: desktops.map { (117 + $0, DesktopShortcuts.standard(for: $0)!) })
    }

    func set(_ shortcut: SystemShortcut?, desktop: Int) {
        shortcuts[117 + desktop] = shortcut
    }

    func shortcut(_ id: Int) -> SystemShortcut? {
        shortcuts[id]
    }

    func turnOn(_ shortcuts: [Int: SystemShortcut]) {
        if isWritable {
            self.shortcuts.merge(shortcuts) { _, new in new }
        }
    }
}

private func withShortcuts(_ store: TestShortcuts, _ test: (TestShortcuts) throws -> Void) rethrows {
    let previous = DesktopShortcuts.store
    DesktopShortcuts.store = store
    defer { DesktopShortcuts.store = previous }
    try test(store)
}

private func display(_ id: String) -> DisplayInfo {
    DisplayInfo(id: id, name: id, frame: .zero)
}

func testDesktopShortcutsAreThoseOfMacOS() throws {
    let first = try require(DesktopShortcuts.standard(for: 1), "desktop 1 needs a shortcut")
    let tenth = try require(DesktopShortcuts.standard(for: 10), "desktop 10 needs a shortcut")
    let last = try require(DesktopShortcuts.standard(for: 16), "desktop 16 needs a shortcut")
    try expect(first == SystemShortcut(keyCode: 18, modifiers: 262_144), "desktop 1 should use Control+1")
    try expect(tenth == SystemShortcut(keyCode: 29, modifiers: 262_144), "desktop 10 should use Control+0")
    try expect(last == SystemShortcut(keyCode: 22, modifiers: 786_432), "desktop 16 should use Control+Option+6")
    try expect(DesktopShortcuts.standard(for: 0) == nil && DesktopShortcuts.standard(for: 17) == nil, "macOS has 16 of them")

    // The list that macOS itself uses for the Keyboard settings.
    let list = "/System/Library/ExtensionKit/Extensions/KeyboardSettings.appex/Contents/Resources/DefaultSpacesShortcuts.xml"
    if let entries = NSArray(contentsOfFile: list) as? [[String: Any]] {
        let shortcuts = entries.map { entry in
            [entry["sybmolichotkey"], entry["key"], entry["modifier"]].map { ($0 as? NSNumber)?.intValue }
        }
        let own = DesktopShortcuts.desktops.map { desktop -> [Int?] in
            let shortcut = DesktopShortcuts.standard(for: desktop)!
            return [117 + desktop, Int(shortcut.keyCode), Int(shortcut.modifiers)]
        }
        try expect(shortcuts == own, "macOS has other shortcuts for its desktops: \(shortcuts)")
    }

    try expect(SystemShortcut(stored: last.stored) == last, "a saved shortcut should be the same afterwards")
    var off = last.stored
    off["enabled"] = false
    try expect(SystemShortcut(stored: off) == nil, "a shortcut that is off should not count")
    try expect(SystemShortcut(stored: ["enabled": true]) == nil, "an entry without keys should not count")
}

func testDisplaysSwitchTogetherIfTheirKeysFit() throws {
    let displays = [display("1"), display("2"), display("3")]
    var work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["1": 2, "2": 7, "3": 12])
    func batches() -> [[String]] {
        SpaceSwitcher.modifierSeparatedDisplayBatches(configuration: work, displays: displays).map { $0.map(\.id) }
    }

    try withShortcuts(TestShortcuts()) { store in
        try expect(batches() == [["1", "2"], ["3"]], "Control and Control+Option should be pressed one after the other")
        try expect(SpaceSwitcher.problem(with: work, displays: displays) == nil, "all desktops have a shortcut")

        store.set(SystemShortcut(keyCode: 122, modifiers: CGEventFlags.maskCommand.rawValue), desktop: 7)
        try expect(batches() == [["1"], ["3"], ["2"]], "the app should press the keys that somebody has chosen")

        store.set(nil, desktop: 2)
        try expect(batches() == [["3"], ["2"]], "a shortcut that is off should not stop the other displays")
        let problem = try require(SpaceSwitcher.problem(with: work, displays: displays), "one shortcut is off")
        try expect(problem.contains("desktop 2 yet"), "the message should name the desktop: \(problem)")

        work.assignments["3"] = 17
        try expect(batches() == [["2"]], "a desktop without a shortcut should not stop the other displays")
        let limit = try require(SpaceSwitcher.problem(with: work, displays: displays), "desktop 17 has no shortcut")
        try expect(limit.contains("desktop 17") && limit.contains("16 desktops"), "the message should tell the limit: \(limit)")
    }
}

func testTheAppTurnsOnOnlyWhatIsOff() throws {
    try withShortcuts(TestShortcuts(desktops: [1])) { store in
        let own = SystemShortcut(keyCode: 122, modifiers: CGEventFlags.maskCommand.rawValue)
        store.set(own, desktop: 3)
        try expect(DesktopShortcuts.turnedOff(among: [3, 4, 2, 1, 17, 2]) == [2, 4], "17 has none, 1 and 3 are on")
        try expect(DesktopShortcuts.turnOn([1, 2, 3, 4, 17]), "all of them should be on afterwards")
        try expect(DesktopShortcuts.current(for: 3) == own, "keys that somebody has chosen should stay")
        try expect(DesktopShortcuts.current(for: 4) == DesktopShortcuts.standard(for: 4), "the others get the usual keys")
        try expect(DesktopShortcuts.current(for: 17) == nil, "macOS has no shortcut for desktop 17")

        store.set(nil, desktop: 4)
        store.isWritable = false
        try expect(!DesktopShortcuts.turnOn([4]), "the app should notice if macOS does not take it")
    }
}

func testDesktopShortcutsNeedOneAnswer() throws {
    let app = testApp
    let settings = app.settings
    defer { app.settings = settings }
    let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["1": 5])
    try withShortcuts(TestShortcuts(desktops: [1])) { _ in
        app.settings.turnsOnDesktopShortcuts = nil
        app.missingSetup.prepare(for: work, displays: [display("1")])
        try expect(DesktopShortcuts.current(for: 5) == nil, "the app should not change macOS without an answer")
        app.settings.turnsOnDesktopShortcuts = true
        app.missingSetup.prepare(for: work, displays: [display("1")])
        try expect(DesktopShortcuts.current(for: 5) != nil, "after that, new desktops need no further question")
    }
}

func testTheSettingsShowWhatIsMissing() throws {
    let app = testApp
    let settings = app.settings
    let desktops = app.desktopSpaceIDByDisplayID
    let setup = MissingSetup(app: app)
    defer {
        app.settings = settings
        app.desktopSpaceIDByDisplayID = desktops
    }
    app.desktopSpaceIDByDisplayID = ["1": [1: 11, 2: 12], "2": [3: 13]]
    try withShortcuts(TestShortcuts(desktops: [1])) { _ in
        var hasAccess = false
        setup.hasAccess = { hasAccess }
        setup.refresh()
        try expect(
            setup.items == [.init(id: .accessibility), .init(id: .shortcuts, desktops: [2, 3])],
            "both should be missing: \(setup.items)"
        )

        setup.turnOnShortcuts()
        try expect(app.settings.turnsOnDesktopShortcuts == true, "the answer should be remembered")
        try expect(setup.items.map(\.isDone) == [false, true], "the row should show that it has worked")

        hasAccess = true
        setup.refresh()
        try expect(setup.items.map(\.isDone) == [true, true], "both should be done")
        RunLoop.main.run(until: Date().addingTimeInterval(MissingSetup.timeToSeeSuccess + 0.3))
        try expect(setup.items.isEmpty, "nothing should stay if nothing is missing")
        setup.refresh()
        try expect(setup.items.isEmpty, "a new look should not bring the rows back")
    }
}

func testTheGuideStaysAtTheSystemSettings() throws {
    let screen = NSRect(x: 0, y: 0, width: 1512, height: 900)
    let card = NSSize(width: 340, height: 110)
    let high = SettingsGuide.origin(of: card, at: NSRect(x: 200, y: 200, width: 720, height: 600), on: [screen])
    try expect(high == NSPoint(x: 505, y: 80), "the card should be below the pages of the window: \(high)")
    let low = SettingsGuide.origin(of: card, at: NSRect(x: 200, y: 40, width: 720, height: 800), on: [screen])
    try expect(low.y == 54, "without space below, the card should be inside of the window: \(low)")
}
