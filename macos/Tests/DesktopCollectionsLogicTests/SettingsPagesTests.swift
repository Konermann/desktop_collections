import AppKit

private let app = testApp

/// Builds every page like the real window, in its smallest size and without showing it.
func testEverySettingsPageCanBeShown() throws {
    _ = NSApplication.shared
    app.displays = [display("left")]
    app.settings = AppSettings(selectedConfigurationID: nil, configurations: [
        DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1])
    ])
    app.settingsWindowCoordinator.buildWindow()
    let window = try require(app.window, "expected a window")
    defer { app.settingsWindowCoordinator.releaseWindow() }
    window.setContentSize(SettingsWindowMetrics.minimumContentSize)
    for tab in SettingsTab.allCases {
        app.settingsWindowModel.selectTab(tab)
        window.layoutIfNeeded()
        try expect(window.title == tab.title, "expected the page \(tab.title), got \(window.title)")
        try expect(
            window.contentLayoutRect.width == SettingsWindowMetrics.minimumContentSize.width,
            "the page \(tab.title) must not make the window wider"
        )
    }
    try expect(!window.isVisible, "tests must not show a window")
}

func testAClosedSettingsWindowLeavesNothingBehind() throws {
    _ = NSApplication.shared
    let coordinator = app.settingsWindowCoordinator
    app.displays = [display("left")]
    app.settings = AppSettings(selectedConfigurationID: nil, configurations: [
        DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1])
    ])
    defer {
        coordinator.patience = 30
        app.settingsWindowModel.selectTab(.collections)
        coordinator.releaseWindow()
    }
    let size = NSSize(width: SettingsWindowMetrics.minimumContentSize.width + 30, height: SettingsWindowMetrics.minimumContentSize.height + 20)
    weak var window: NSWindow?
    weak var page: NSView?
    try autoreleasepool {
        coordinator.buildWindow()
        window = app.window
        try require(window, "expected a window").setContentSize(size)
        for tab in SettingsTab.allCases {
            app.settingsWindowModel.selectTab(tab)
            window?.layoutIfNeeded()
        }
        page = window?.contentView

        // Somebody opens it again right away.
        coordinator.patience = 0.02
        coordinator.releaseWindowLater()
        coordinator.keepWindow()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        try expect(app.window != nil && app.window === window, "a window that is needed again should stay")
        coordinator.releaseWindowLater()
    }
    wait { window == nil && page == nil }
    try expect(app.window == nil && window == nil, "nobody should hold the closed window")
    try expect(page == nil, "nobody should hold its pages")

    // Links and the menu can choose a page while there is no window.
    app.settingsWindowModel.selectTab(.links)
    coordinator.refreshSelectedPage()
    coordinator.refreshIfVisible()
    coordinator.buildWindow()
    let next = try require(app.window, "expected a new window")
    next.layoutIfNeeded()
    try expect(next.title == SettingsTab.links.title, "expected the chosen page, got \(next.title)")
    try expect(next.contentRect(forFrameRect: next.frame).size == size, "the window should keep its size, got \(next.frame.size)")
    app.settingsWindowModel.selectTab(.collections)
    next.layoutIfNeeded()
    try expect(
        !views(SwitcherOverlayView.self, in: next.contentView!).isEmpty,
        "the new window should show the switcher again"
    )
}

private func views<Found: NSView>(_ type: Found.Type, in view: NSView) -> [Found] {
    view.subviews.flatMap { ($0 as? Found).map { [$0] } ?? views(type, in: $0) }
}

/// Lets a page redraw and take the keyboard.
private func wait(until isDone: () -> Bool) {
    let deadline = Date().addingTimeInterval(3)
    while !isDone(), Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
}

func testKeyboardReachesTheFieldsOfThePages() throws {
    _ = NSApplication.shared
    let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1])
    app.displays = [display("left")]
    app.settings = AppSettings(selectedConfigurationID: work.id, configurations: [work])
    app.settingsWindowCoordinator.buildWindow()
    let window = try require(app.window, "expected a window")
    defer {
        app.settingsWindowModel.selectTab(.collections)
        app.settingsWindowCoordinator.releaseWindow()
    }

    app.settingsWindowModel.selectTab(.collections)
    for time in ["first", "second", "third"] {
        app.collectionsPageModel.renamedID = work.id
        wait { window.firstResponder is NSText }
        let editor = try require(window.firstResponder as? NSText, "the \(time) new name should get the keyboard")
        editor.insertText("Job, \(time)")
        window.makeFirstResponder(nil)
        wait { app.collectionsPageModel.renamedID == nil }
        let name = app.settings.configurations[0].name
        try expect(name == "Job, \(time)", "leaving the field should save the \(time) name, got \(name)")
    }

    app.settingsWindowModel.selectTab(.shortcuts)
    wait { !views(ShortcutRecorderView.self, in: window.contentView!).isEmpty }
    let recorder = try require(views(ShortcutRecorderView.self, in: window.contentView!).first, "expected a recorder")
    try expect(recorder.accessibilityPerformPress(), "a recorder should react like a button")
    wait { app.shortcutSettingsController.recordedKind != nil }
    let kind = try require(app.shortcutSettingsController.recordedKind, "the page should ask for new keys")
    // The page has drawn other keys below the recorder in the meantime.
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    try expect(window.firstResponder === recorder && recorder.isRecording, "the new keys should reach the recorder")
    window.makeFirstResponder(nil)
    wait { app.shortcutSettingsController.recordedKind == nil }
    try expect(app.shortcutSettingsController.recordedKind == nil, "leaving \(kind.title) should end the waiting")
}

func testAHiddenAppIsInNoOtherPlace() throws {
    let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1])
    let notes = known("notes", "Notes")
    app.settings = AppSettings(selectedConfigurationID: work.id, configurations: [work])
    defer { app.settings = AppSettings(selectedConfigurationID: nil, configurations: []) }
    app.settingsService.setSwitcherApplication(notes, inCollectionKey: work.id.uuidString, isOn: true)
    try expect(app.appSettingsController.apps(in: .collection(work.id)).map(\.id) == ["notes"], "expected the app at work")

    app.settingsService.setSwitcherApplicationHidden(notes, isHidden: true)
    try expect(app.appSettingsController.apps(in: .collection(work.id)).isEmpty, "the switcher does not show it at work")
    let hidden = try require(app.appSettingsController.apps(in: .hidden).first, "expected the hidden app")
    try expect(hidden.places == [.hidden], "a hidden app should not look as if it appeared somewhere")
}

func testSwitcherPreviewLeavesNoTrace() throws {
    _ = NSApplication.shared
    let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1])
    let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: ["left": 2])
    app.displays = [display("left")]
    app.settings = AppSettings(selectedConfigurationID: work.id, configurations: [work, study])
    app.settings.switcherEverywhereAppsDisplayMode = .hidden
    app.settings.switcherSearchAllCollections = false
    app.settings.switcherCollectionApps = [
        work.id.uuidString: [known("editor", "Editor"), known("mail", "Mail")],
        study.id.uuidString: [known("reader", "Reader")],
        AppCoordinator.switcherQuickAccessKey: [known("notes", "Notes")]
    ]
    let switcher = app.switcherCoordinator
    switcher.renderingController.visibleFrameOverride = NSRect(x: 0, y: 0, width: 1440, height: 900)
    defer {
        switcher.renderingController.visibleFrameOverride = nil
        app.settings.switcherCollectionApps = nil
    }

    let preview = SwitcherPreviewView(renderer: SwitcherPreviewRenderer(app: app))
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 600, height: 300), styleMask: .borderless, backing: .buffered, defer: true
    )
    window.isReleasedWhenClosed = false
    window.contentView = preview
    var revision = 0
    func picture(_ variant: SwitcherPreviewRenderer.Variant?) throws -> Data {
        revision += 1
        preview.show(variant, revision: revision)
        window.layoutIfNeeded()
        let bitmap = preview.bitmapImageRepForCachingDisplay(in: preview.bounds)
        let picture = try require(bitmap, "expected a picture of \(String(describing: variant))")
        preview.cacheDisplay(in: preview.bounds, to: picture)
        return try require(picture.tiffRepresentation, "expected a picture of \(String(describing: variant))")
    }
    let settings = try JSONEncoder().encode(app.settings).count
    let now = try picture(nil)
    let options = SwitcherOption.allCases.flatMap { option in
        [true, false].map { SwitcherPreviewRenderer.Variant.option(option, isOn: $0) }
    }
    let modes = SwitcherEverywhereAppsDisplayMode.allCases.map(SwitcherPreviewRenderer.Variant.quickAccess)
    for variant in options + modes {
        _ = try picture(variant)
        try expect(try picture(nil) == now, "the preview of \(variant) must not change the switcher")
    }
    try expect(try JSONEncoder().encode(app.settings).count == settings, "a preview must not change the settings")
    try expect(switcher.searchQuery.isEmpty && switcher.rows.isEmpty, "nothing of the preview may stay in the switcher")

    try expect(try picture(.quickAccess(.hidden)) == now, "the preview of the chosen mode looks like now")
    try expect(try picture(.quickAccess(.separateTopRow)) != now, "Quick Access should appear while the pointer is on it")
    try expect(try picture(.option(.searchesAllCollections, isOn: true)) != now, "the preview should show a search")
    try expect(switcher.renderer.panel == nil && !window.isVisible, "the preview does not need the real switcher")

    func views(in view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap(views)
    }
    try expect(views(in: preview).allSatisfy { !$0.acceptsFirstResponder }, "the keyboard has nothing to do in a picture")
}

func testPicturesEndAsTheyBegin() throws {
    func numbers(_ shape: PictureShape) -> [Double] {
        let place: [Double] = switch shape.kind {
        case .box(let frame, let radius), .outline(let frame, let radius, _):
            [frame.minX, frame.minY, frame.width, frame.height, radius]
        case .line(let start, let end, let progress): [start.x, start.y, end.x, end.y, progress * 100]
        case .text(let text, let center): [center.x, center.y, Double(text.count) * 100]
        }
        return place + [shape.opacity * 100]
    }
    /// How different two moments look.
    func difference(_ first: [PictureShape], _ second: [PictureShape]) -> Double {
        let first = first.map(numbers), second = second.map(numbers)
        guard first.map(\.count) == second.map(\.count) else {
            return .infinity
        }
        return zip(first.joined(), second.joined()).map { abs($0 - $1) }.max() ?? 0
    }
    let answers = SwitcherOption.allCases.map { option in [true, false].map { PictureScene.option(option, isOn: $0) } } +
        [[.windows(perCollection: true), .windows(perCollection: false)]] +
        [SwitcherEverywhereAppsDisplayMode.allCases.map(PictureScene.quickAccess)]
    for scenes in answers {
        for (index, scene) in scenes.enumerated() {
            let start = scene.shapes(at: 0)
            try expect(difference(start, scene.shapes(at: scene.length)) < 0.5, "\(scene) should end as it begins")
            for other in scenes[..<index] {
                try expect(difference(start, other.shapes(at: 0)) > 10, "\(scene) and \(other) look the same")
            }
            var last = start
            for step in 1...Int(scene.length * 60) {
                let shapes = scene.shapes(at: Double(step) / 60)
                try expect(difference(last, shapes) <= 100, "\(scene) should not jump after \(Double(step) / 60) seconds")
                last = shapes
                for case .box(let frame, _) in shapes.map(\.kind) {
                    let area = CGRect(origin: .zero, size: PictureScene.size)
                    try expect(area.contains(frame), "\(scene) should stay inside of its picture, not at \(frame)")
                }
            }
        }
    }
}

func testShortcutRecorder() throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: .titled, backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    let recorder = ShortcutRecorderView(frame: NSRect(x: 0, y: 0, width: 100, height: 30))
    window.contentView?.addSubview(recorder)
    var shortcuts: [KeyboardShortcut] = [], clears = 0, states: [Bool] = []
    recorder.onShortcut = { shortcuts.append($0) }
    recorder.onClear = { clears += 1 }
    recorder.onRecordingChanged = { states.append($0) }

    func press(_ keyCode: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = []) throws {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
        )
        recorder.keyDown(with: try require(event, "expected an event"))
    }

    try expect(window.makeFirstResponder(recorder), "the keyboard should reach the shortcut")
    try expect(!recorder.isRecording, "going there with Tab must not wait for a shortcut yet")
    try press(49, " ")
    try expect(recorder.isRecording, "Space should start")
    try press(7, "x", [.control, .option])
    try expect(shortcuts.map(\.keyCaps) == [["⌃", "⌥", "X"]], "expected the pressed keys, got \(shortcuts)")
    try expect(!recorder.isRecording && window.firstResponder !== recorder, "a new shortcut should end it")

    window.makeFirstResponder(recorder)
    try press(36, "\r")
    try press(53, "\u{1b}")
    try expect(!recorder.isRecording && shortcuts.count == 1, "Esc should keep the old shortcut")

    window.makeFirstResponder(recorder)
    try press(36, "\r")
    try press(51, "\u{7f}")
    try expect(clears == 1 && !recorder.isRecording, "Delete should remove the shortcut")

    window.makeFirstResponder(recorder)
    try press(36, "\r")
    window.makeFirstResponder(nil)
    try expect(states == [true, false, true, false, true, false, true, false], "leaving the shortcut should end it")
}

func testShortcutsLookLikeKeys() throws {
    try expect(KeyboardShortcut.defaultWindowSwitcher.keyCaps == ["⌥ Option", "Tab"], "a single modifier needs its name")
    try expect(KeyboardShortcut.defaultNext.keyCaps == ["⌃", "⌥", "→"], "arrow keys should show their arrow")
}
