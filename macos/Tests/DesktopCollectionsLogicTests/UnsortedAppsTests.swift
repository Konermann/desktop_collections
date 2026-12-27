import AppKit

private let app = testApp
private let switcher = testApp.switcherCoordinator
private let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1])
private let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: ["left": 2])

private let editor = "/Applications/Editor.app"
private let reader = "/Applications/Reader.app"
private let notes = "/Applications/Notes.app"
private let terminal = "/Applications/Terminal.app"

/// Work with an editor, Study with a reader, notes in Quick Access, and a terminal that nobody has sorted. The
/// terminal has a window in Study.
private func withSwitcher(_ test: () throws -> Void) throws {
    app.displays = [display("left")]
    app.settings = AppSettings(selectedConfigurationID: work.id, configurations: [work, study])
    app.settings.switcherEverywhereAppsDisplayMode = .separateTopRow
    app.settings.switcherCollectionApps = [
        work.id.uuidString: [known(editor, "Editor")],
        study.id.uuidString: [known(reader, "Reader")],
        AppCoordinator.switcherQuickAccessKey: [known(notes, "Notes")]
    ]
    runningTestApps = [editor, reader, notes, terminal].enumerated().map { index, path in
        TestApplication(path: path, processIdentifier: 920_001 + pid_t(index))
    }
    switcher.discoveryController.runningApplications.refresh()
    let content = switcher.content
    defer {
        switcher.content = content
        switcher.renderingController.visibleFrameOverride = nil
        app.settings.switcherCollectionApps = nil
        runningTestApps = []
        switcher.discoveryController.runningApplications.refresh()
    }
    switcher.searchQuery = ""
    switcher.prepareRows()
    let key = try require(switcher.unsortedItems.first, "the terminal runs without a place").dedupeKey
    switcher.unexpectedAppsController.apply(SwitcherPlacementSnapshot(
        id: UUID(),
        capturedAt: .distantFuture,
        knownWindowsByProcessID: [:],
        spaceIDsByItemKey: [key: [102]],
        openWindowSpaceIDsByItemKey: [:],
        openWindowItemKeys: [],
        targetSpaceIDsByConfigurationID: [work.id: [101], study.id: [102]]
    ), refreshSelection: true)
    try test()
}

private func select(_ row: Int, search: String = "") {
    switcher.selectedCollectionIndex = row
    switcher.selectedIndex = 0
    switcher.searchQuery = search
    switcher.inputSelectionController.refreshSelectedSwitcherItems()
}

private var names: [String] {
    switcher.items.map(\.name)
}

func testAppsWithoutAPlaceAreBesideEveryCollection() throws {
    try withSwitcher {
        let rows = switcher.rows.map(\.configuration.name)
        try expect(rows == ["Quick Access", "Work", "Study"], "expected three rows, got \(rows)")
        select(1)
        try expect(names == ["Editor", "Terminal"], "the keys go on from the apps of Work, got \(names)")
        select(2)
        try expect(names == ["Reader", "Terminal"], "its window makes it no guest of Study, got \(names)")
        select(0)
        try expect(names == ["Notes"], "Quick Access has no space for it, got \(names)")

        app.settings.switcherSearchAllCollections = false
        select(1, search: "term")
        try expect(names == ["Terminal"], "every search finds it")
        try expect(switcher.items[0].searchTargetConfigurationID == study.id, "the result says where its window is")
        select(2, search: "term")
        try expect(switcher.items[0].searchTargetConfigurationID == nil, "its window is here")
    }
}

func testAnAppWithoutAPlaceLeadsToItsWindow() throws {
    try withSwitcher {
        let search = switcher.searchController
        select(1)
        let index = search.rebaseRemoteResultForActivation(switcher.items[1])
        try expect(switcher.selectedCollectionIndex == 2, "its window is in Study")
        try expect(index == 1 && names == ["Reader", "Terminal"], "the same app is chosen there")
        try expect(search.rebaseRemoteResultForActivation(switcher.items[1]) == nil, "and now it can come to the front")

        select(1)
        try expect(search.rebaseRemoteResultForActivation(switcher.items[0]) == nil, "the others stay in their collection")
        app.settings.switcherWindowPerCollectionApps = [known(terminal, "Terminal")]
        try expect(
            search.rebaseRemoteResultForActivation(switcher.items[1]) == nil,
            "an app with a window in each collection opens one here"
        )
    }
}

func testTheBoxForAppsWithoutAPlace() throws {
    _ = NSApplication.shared
    try withSwitcher {
        let views = SwitcherRenderer()
        let overlay = views.buildOverlay(around: NSView())
        func all<View: NSView>(_ type: View.Type, in view: NSView) -> [View] {
            view.subviews.flatMap { subview in
                subview.isHidden ? [] : [subview as? View].compactMap { $0 } + all(type, in: subview)
            }
        }
        func draw(width: CGFloat, row: Int) throws -> (own: NSRect, box: NSRect)? {
            select(row)
            switcher.renderingController.visibleFrameOverride = NSRect(x: 0, y: 0, width: width, height: 900)
            overlay.frame = NSRect(x: 0, y: 0, width: width, height: 900)
            switcher.renderingController.renderSwitcherItems(into: views)
            let canvas = try require(views.rowsCanvas, "expected the rows")
            guard let box = all(SwitcherUnsortedGroupView.self, in: canvas).first else {
                return nil
            }
            let tiles = try require(views.renderedIconViewsByRowIndex[row], "expected the apps of the row")
            try expect(tiles.count == 2, "both apps can be chosen")
            let frames = tiles.map { $0.convert($0.bounds, to: canvas) }
            let group = box.convert(box.bounds, to: canvas)
            try expect(group.contains(frames[1]) && !group.intersects(frames[0]), "only the terminal is in the box")
            try expect(canvas.bounds.contains(group), "the box is inside the panel")
            return (frames[0], group)
        }

        let wide = try require(draw(width: 1440, row: 1), "something is not sorted")
        try expect(wide.box.minX > wide.own.maxX && wide.box.maxY > wide.own.minY, "there is room beside the editor")
        let narrow = try require(draw(width: 390, row: 1), "something is not sorted")
        try expect(narrow.box.minY > narrow.own.maxY, "without room, the box is below")

        _ = try draw(width: 1440, row: 1)
        let title = try require(
            all(SwitcherLabelField.self, in: overlay).first { $0.stringValue.hasPrefix(SwitcherUnsortedGroupView.title) },
            "the box has a title"
        )
        let middle = title.convert(NSPoint(x: title.bounds.midX, y: title.bounds.midY), to: overlay)
        try expect(overlay.hitTest(middle) === title, "a click on the title opens the settings")

        try expect(draw(width: 1440, row: 0) == nil, "Quick Access has no box")
        switcher.unsortedItems = []
        try expect(draw(width: 1440, row: 1) == nil, "nothing is left to sort")
    }
}
