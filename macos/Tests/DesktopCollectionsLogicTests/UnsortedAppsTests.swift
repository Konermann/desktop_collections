import AppKit

private let app = testApp
private let switcher = testApp.switcherCoordinator
private let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1])
private let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: ["left": 2])
private let personal = DesktopConfiguration(id: UUID(), name: "Personal", assignments: ["left": 3])

private let editor = "/Applications/Editor.app"
private let reader = "/Applications/Reader.app"
private let notes = "/Applications/Notes.app"
private let terminal = "/Applications/Terminal.app"
private let terminalID: pid_t = 920_004

/// Work with an editor, Study with a reader, Personal without an app, notes in Quick Access, and a terminal that
/// nobody has sorted. The terminal has a window in Study.
private func withSwitcher(terminalSpaces: Set<SpaceID> = [102], _ test: () throws -> Void) throws {
    app.displays = [display("left")]
    app.desktopSpaceIDByDisplayID = ["left": [1: 101, 2: 102, 3: 103]]
    app.managedDisplayIDByDisplayID = ["left": "left"]
    app.settings = AppSettings(selectedConfigurationID: work.id, configurations: [work, study, personal])
    app.settings.switcherEverywhereAppsDisplayMode = .separateTopRow
    app.settings.switcherCollectionApps = [
        work.id.uuidString: [known(editor, "Editor")],
        study.id.uuidString: [known(reader, "Reader")],
        AppCoordinator.switcherQuickAccessKey: [known(notes, "Notes")]
    ]
    runningTestApps = [editor, reader, notes, terminal].enumerated().map { index, path in
        TestApplication(path: path, processIdentifier: terminalID - 3 + pid_t(index))
    }
    switcher.discoveryController.runningApplications.refresh()
    let content = switcher.content
    let terminalWindows = [
        terminalID: SwitcherKnownWindows(
            ids: [1], spaceIDs: terminalSpaces, spaceIDsByWindowID: [1: terminalSpaces], isComplete: true
        )
    ]
    switcher.placementService.installKnownWindowsSnapshot(terminalWindows)
    defer {
        switcher.content = content
        switcher.placementService.invalidateCache()
        switcher.renderingController.visibleFrameOverride = nil
        app.settings.switcherCollectionApps = nil
        app.desktopSpaceIDByDisplayID = [:]
        app.managedDisplayIDByDisplayID = [:]
        runningTestApps = []
        switcher.discoveryController.runningApplications.refresh()
    }
    switcher.searchQuery = ""
    switcher.prepareRows()
    let key = try require(switcher.rows.unsortedItems.first, "the terminal runs without a place").dedupeKey
    switcher.unexpectedAppsController.apply(SwitcherPlacementSnapshot(
        id: UUID(),
        capturedAt: .distantFuture,
        knownWindowsByProcessID: terminalWindows,
        spaceIDsByItemKey: [key: terminalSpaces],
        openWindowSpaceIDsByItemKey: [:],
        openWindowItemKeys: [],
        targetSpaceIDsByConfigurationID: [work.id: [101], study.id: [102], personal.id: [103]]
    ), refreshSelection: true)
    try test()
}

private func select(_ row: String, search: String = "") throws {
    switcher.selectedCollectionIndex = try require(
        switcher.rows.firstIndex { $0.configuration.name == row }, "expected the row \(row)"
    )
    switcher.selectedIndex = 0
    switcher.searchQuery = search
    switcher.inputSelectionController.refreshSelectedSwitcherItems()
}

private var names: [String] {
    switcher.items.map(\.name)
}

private var shownRows: [String] {
    switcher.renderingController.displayedSwitcherRows().map(\.row.configuration.name)
}

func testAppsWithoutAPlaceAreOnlyNextToTheFirstAndTheLastCollection() throws {
    try withSwitcher {
        let selected = switcher.rows[switcher.selectedCollectionIndex].configuration.name
        try expect(selected == "Work", "the switcher opens with the collection on the screen, got \(selected)")
        try expect(shownRows == ["Quick Access", "Not sorted yet", "Work", "Study"], "got \(shownRows)")
        try select("Study")
        try expect(shownRows == ["Quick Access", "Work", "Study", "Personal"], "nothing in between, got \(shownRows)")
        try select("Personal")
        try expect(shownRows == ["Quick Access", "Study", "Personal", "Not sorted yet"], "got \(shownRows)")
        try select("Not sorted yet")
        try expect(shownRows == ["Quick Access", "Personal", "Not sorted yet", "Work"], "got \(shownRows)")

        app.settings.selectedConfigurationID = UUID()
        let first = switcher.renderingController.selectedConfigurationSwitcherRowIndex()
        try expect(switcher.rows[first].configuration.name == "Work", "only a collection can be on the screen")
    }
}

func testAnAppWithoutAPlaceIsAGuestWhereItsWindowIs() throws {
    try withSwitcher {
        for (row, expected) in [
            ("Quick Access", ["Notes"]), ("Not sorted yet", ["Terminal"]), ("Work", ["Editor"]),
            ("Study", ["Reader", "Terminal"]), ("Personal", [])
        ] {
            try select(row)
            try expect(names == expected, "\(row): got \(names)")
        }
        let study = try require(switcher.rows.first { $0.configuration.name == "Study" }, "expected Study")
        try expect(study.items[1].collectionRole == .unexpectedlyPresent, "it is there because of its window")
    }
    try withSwitcher(terminalSpaces: [101, 102, 103]) {
        try expect(
            !switcher.rows.contains { $0.isCollection && $0.items.contains { $0.name == "Terminal" } },
            "a window on all desktops must not bring the app into every collection"
        )
    }
}

func testASearchFindsAppsWithoutAPlace() throws {
    try withSwitcher {
        for searchesAll in [true, false] {
            app.settings.switcherSearchAllCollections = searchesAll
            try select("Work", search: "term")
            try expect(names == ["Terminal"], "every search finds it")
            try expect(switcher.items[0].searchTargetConfigurationID == study.id, "the result says where its window is")
            try select("Study", search: "term")
            try expect(names == ["Terminal"] && switcher.items[0].searchTargetConfigurationID == nil, "its window is here")

            for row in ["Not sorted yet", "Quick Access"] {
                try select(row, search: "e")
                let expected = searchesAll ? ["Editor", "Terminal", "Notes", "Reader"] : ["Editor", "Terminal", "Notes"]
                try expect(Set(names) == Set(expected), "\(row) has no apps of its own to search, got \(names)")
                let result = try require(switcher.items.first { $0.name == "Editor" }, "expected the editor")
                let status = switcher.placementController.status(
                    for: result,
                    in: switcher.rows[switcher.selectedCollectionIndex],
                    opensWindowPerCollection: false
                )
                try expect(!status.note.hasPrefix("Switch to"), "Work is on the screen already, got \(status.note)")
            }
        }
    }
}

func testAnAppWithoutAPlaceLeadsToItsWindow() throws {
    try withSwitcher {
        let search = switcher.searchController
        func chosenRow() -> String {
            switcher.rows[switcher.selectedCollectionIndex].configuration.name
        }
        try select("Not sorted yet")
        let index = search.rebaseRemoteResultForActivation(switcher.items[0])
        try expect(chosenRow() == "Study", "its window is in Study")
        try expect(index == 1 && names == ["Reader", "Terminal"], "the same app is chosen there")
        try expect(search.rebaseRemoteResultForActivation(switcher.items[1]) == nil, "and now it can come to the front")

        app.settings.selectedConfigurationID = study.id
        try select("Not sorted yet")
        try expect(search.rebaseRemoteResultForActivation(switcher.items[0]) == nil, "Study is on the screen already")

        app.settings.selectedConfigurationID = work.id
        app.settings.switcherWindowPerCollectionApps = [known(terminal, "Terminal")]
        try expect(
            search.rebaseRemoteResultForActivation(switcher.items[0]) == nil && chosenRow() == "Not sorted yet",
            "an app with a window in each collection opens one here"
        )
        try expect(
            !switcher.activationController.applySwitcherCollectionIfNeeded(at: switcher.selectedCollectionIndex, force: true),
            "it is no collection, so there are no desktops to go to"
        )
    }
}

func testAnAppWithoutAPlaceSaysWhatChoosingItDoes() throws {
    // Work is on the screen. A browser opens a window there, unless it has one.
    for (space, opensWindows, note) in [
        (SpaceID(101), true, "In Work"), (102, true, "Running"), (101, false, "In Work"), (102, false, "In Study")
    ] {
        try withSwitcher(terminalSpaces: [space]) {
            switcher.placementController.updateNames()
            let row = try require(switcher.rows.first { $0.kind == .unsorted }, "expected its row")
            let status = switcher.placementController.status(
                for: row.items[0], in: row, opensWindowPerCollection: opensWindows
            )
            try expect(status.note == note && status.mark == .none, "\(status.note) in \(status.mark) instead of \(note)")
            let opensOne = status.detail.hasSuffix("Choosing it opens a window here.")
            try expect(opensOne == (note == "Running"), "the text should say what happens: \(status.detail)")
        }
    }
}

func testTheTitleOfAppsWithoutAPlaceLeadsToTheSettings() throws {
    _ = NSApplication.shared
    try withSwitcher {
        let views = SwitcherRenderer()
        let overlay = views.buildOverlay(around: NSView())
        func title(_ name: String) throws -> SwitcherRowTitleView {
            switcher.renderingController.visibleFrameOverride = NSRect(x: 0, y: 0, width: 1440, height: 900)
            overlay.frame = NSRect(x: 0, y: 0, width: 1440, height: 900)
            switcher.renderingController.renderSwitcherItems(into: views)
            let titles = views.scene?.titleOverlayView.subviews.compactMap { $0 as? SwitcherRowTitleView } ?? []
            return try require(titles.first { !$0.isHidden && $0.content.title?.name == name }, "expected \(name)")
        }
        func takesClick(_ title: SwitcherRowTitleView, at x: CGFloat) -> Bool {
            overlay.hitTest(title.convert(NSPoint(x: x, y: title.bounds.midY), to: overlay)) === title
        }

        try select("Work")
        let small = try title("Not sorted yet")
        try expect(small.content.title?.end == SwitcherRowTitle.End.none, "only the current one leads somewhere else")
        try expect(takesClick(small, at: small.bounds.midX), "a click selects the row")
        try expect(takesClick(small, at: 10), "anywhere on its line")
        let current = try title("Work")
        try expect(!takesClick(current, at: current.bounds.midX), "the title of a collection does nothing")

        try select("Not sorted yet")
        let large = try title("Not sorted yet")
        try expect(large.content.title?.end == .arrow && large.toolTip != nil, "the title says that it leads somewhere")
        try expect(takesClick(large, at: large.bounds.midX), "a click on it opens the settings")
        try expect(!takesClick(large, at: 10), "a click beside it closes the switcher")
        try select("Not sorted yet", search: "term")
        try expect(try title("Not sorted yet").onClick == nil, "nobody wants to leave while typing")
    }
}
