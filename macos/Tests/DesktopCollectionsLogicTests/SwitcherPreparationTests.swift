import AppKit

private let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1])
private let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: ["left": 2])
private let personal = DesktopConfiguration(id: UUID(), name: "Personal", assignments: ["left": 3])
private let running = ["Notes", "Calendar", "Contacts", "Dictionary", "Chess", "Stickies"].enumerated().map { index, name in
    TestApplication(path: path(of: name), processIdentifier: 930_000 + pid_t(index))
}

private let visibleFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)

/// Its own app, because it draws whenever something changes.
private let app: AppCoordinator = {
    let app = AppCoordinator()
    let switcher = app.switcherCoordinator
    switcher.discoveryController.runningApplications.runningApplications = { running }
    switcher.appIdentityCacheController.applicationFolders = []
    app.missingSetup.hasAccess = { true }
    app.displays = [display("left")]
    app.desktopSpaceIDByDisplayID = ["left": [1: 101, 2: 102, 3: 103]]
    app.managedDisplayIDByDisplayID = ["left": "left"]
    app.settings = settings
    switcher.renderingController.visibleFrameOverride = visibleFrame
    switcher.prepareForRuntime()
    return app
}()
private let switcher = app.switcherCoordinator
private let preparation = app.switcherCoordinator.preparation

/// Three collections that share some apps, and Quick Access above them. Stickies is not sorted yet.
private let settings: AppSettings = {
    var settings = AppSettings(selectedConfigurationID: work.id, configurations: [work, study, personal])
    settings.switcherEverywhereAppsDisplayMode = .separateTopRow
    settings.switcherCollectionApps = [
        work.id.uuidString: ["Notes", "Calendar", "Contacts", "Stocks"].map(entry),
        study.id.uuidString: ["Dictionary", "Notes"].map(entry),
        personal.id.uuidString: ["Chess", "Calendar", "Calculator"].map(entry),
        AppCoordinator.switcherQuickAccessKey: ["Notes", "Calendar"].map(entry)
    ]
    // They get the lines, and what they say depends on the collection that is in use.
    settings.switcherWindowPerCollectionApps = ["Notes", "Calendar", "Stickies"].map(entry)
    return settings
}()

private func path(of name: String) -> String {
    "/System/Applications/\(name).app"
}

private func entry(_ name: String) -> SwitcherKnownApp {
    known(path(of: name), name)
}

/// Each app has a window on two of the three desktops, so there are guests, missing windows and lines.
private func snapshot(shiftedBy offset: Int = 0) -> SwitcherPlacementSnapshot {
    var windows: [pid_t: SwitcherKnownWindows] = [:], spaces: [String: Set<SpaceID>] = [:]
    let items = switcher.discoveryController.availableSwitcherCollectionModel().allItems
    for (index, application) in running.enumerated() {
        let ids = [0, 1].map { SpaceID(101 + (index + offset + $0) % 3) }
        windows[application.processIdentifier] = SwitcherKnownWindows(
            ids: Set([0, 1].map { WindowID(index * 10 + $0) }),
            spaceIDs: Set(ids),
            spaceIDsByWindowID: Dictionary(uniqueKeysWithValues: [0, 1].map { (WindowID(index * 10 + $0), [ids[$0]]) }),
            isComplete: true
        )
        if let item = items.first(where: { $0.application === application }) {
            spaces[item.dedupeKey] = Set(ids)
        }
    }
    return SwitcherPlacementSnapshot(
        id: UUID(),
        capturedAt: .distantFuture,
        knownWindowsByProcessID: windows,
        spaceIDsByItemKey: spaces,
        openWindowSpaceIDsByItemKey: spaces,
        openWindowItemKeys: Set(spaces.keys),
        targetSpaceIDsByConfigurationID: [work.id: [101], study.id: [102], personal.id: [103]]
    )
}

private func withSwitcher(_ test: () throws -> Void) throws {
    app.settings = settings
    switcher.placementSnapshotController.cachedSnapshot = snapshot()
    switcher.searchQuery = ""
    switcher.selectedIndexByCollectionID = [:]
    switcher.prepareRows()
    // The icons come a moment later, each in the size of its row.
    for index in switcher.rows.indices {
        switcher.selectedCollectionIndex = index
        switcher.inputSelectionController.refreshSelectedSwitcherItems()
        switcher.renderingController.renderSwitcherItems()
    }
    switcher.prepareRows()
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    // The app has fitted it to the display of this computer, which can be too small for the rows.
    switcher.renderer.panel?.setFrame(visibleFrame, display: false)
    switcher.renderer.overlayView?.layout()
    try test()
    switcher.placementSnapshotController.stop()
    preparation.contentDidChange()
}

/// Everything that somebody can see or hear of the visible rows.
private struct Look: Equatable {
    var words: [String]
    var lines: [String]
    var picture: Data
}

private func look() throws -> Look {
    let scene = try require(switcher.renderer.scene, "something should be drawn")
    var words: [String] = []
    for (row, tiles) in scene.tilesByRowIndex.sorted(by: { $0.key < $1.key }) {
        words += tiles.map { "\(row): \($0.accessibilityLabel() ?? "")\($0.isSelected ? ", selected" : "")" }
    }
    words += scene.titleOverlayView.subviews.compactMap { $0 as? NSTextField }.filter { !$0.isHidden }.map(\.stringValue)
    let lines = scene.connectionView.connections.map { line in
        [line.source, line.destination].map { "\($0.convert($0.bounds, to: scene.view))" }.joined(separator: " to ")
    }
    var picture = Data()
    for part in [scene.rowsCanvas, scene.titleOverlayView] {
        let bitmap = try require(part.bitmapImageRepForCachingDisplay(in: part.bounds), "the rows should have a size")
        part.cacheDisplay(in: part.bounds, to: bitmap)
        picture.append(try require(bitmap.bitmapData, "the rows should have a picture"), count: bitmap.bytesPerPlane)
    }
    return Look(words: words, lines: lines, picture: picture)
}

/// Compares what is on the screen with what the usual way draws.
private func expectToStayTheSame(_ context: String) throws {
    let shown = try look()
    switcher.renderingController.renderSwitcherItems()
    let drawn = try look()
    try expect(shown.words == drawn.words, "\(context): showed \(shown.words) instead of \(drawn.words)")
    try expect(shown.lines == drawn.lines, "\(context): the lines should not move")
    try expect(shown.picture == drawn.picture, "\(context): no pixel should change")
}

func testTheSwitcherOpensWithWhatIsDrawnAlready() throws {
    try withSwitcher {
        switcher.selectedCollectionIndex = 2
        switcher.selectedIndex = 1
        preparation.drawOpening()
        try expect(
            switcher.selectedCollectionIndex == 2 && switcher.selectedIndex == 1,
            "drawing in advance should change nothing for anybody else"
        )
        try expect(preparation.useOpening(), "nothing has changed")
        try expect(switcher.renderingController.selectedSwitcherRow()?.configuration.id == work.id, "Work is on the screen")
        try expect(!preparation.useOpening(), "the next time, something else is right")
        let selected = switcher.items.map(\.id)
        try expect(!(try look().lines.isEmpty), "the windows should be known, with lines to them")
        switcher.prepareRows()
        try expect(switcher.items.map(\.id) == selected, "the same apps in the same order")
        try expectToStayTheSame("opening")
    }
}

func testAChangeDrawsTheSwitcherAgain() throws {
    let changes: [(String, () -> Void)] = [
        ("another app was used", { switcher.activationController.markApplicationUsed(running[4]) }),
        ("other settings", {
            app.settings.selectedConfigurationID = personal.id
            app.saveSettings()
        }),
        ("a window moved", {
            switcher.placementSnapshotController.cachedSnapshot = snapshot(shiftedBy: 1)
            preparation.contentDidChange()
        }),
        ("another display", {
            switcher.renderingController.visibleFrameOverride = NSRect(x: 0, y: 0, width: 1024, height: 700)
        })
    ]
    defer { switcher.renderingController.visibleFrameOverride = visibleFrame }
    try withSwitcher {
        for (name, change) in changes {
            preparation.drawOpening()
            change()
            try expect(!preparation.useOpening(), "\(name): the old picture is wrong")
            preparation.contentDidChange()
            let end = Date().addingTimeInterval(3)
            while !preparation.isOpeningDrawn, Date() < end {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
            try expect(preparation.useOpening(), "\(name): a new one should come by itself")
            switcher.prepareRows()
            try expectToStayTheSame(name)
        }
    }
}

func testARowOneKeyAwayLooksTheSameAfterTheKeyPress() throws {
    for (desktopsFollow, movesOn) in [(true, false), (true, true), (false, false), (false, true)] {
        try withSwitcher {
            app.settings.switcherApplyCollectionWhileBrowsing = desktopsFollow
            let ways = switcher.rows.indices.flatMap { from in switcher.rows.indices.map { (from, $0) } }.filter { $0 != $1 }
            for (from, to) in ways {
                press(from, desktopsFollow)
                switcher.renderingController.renderSwitcherItems()
                switcher.inputSelectionController.selectSwitcherItem(offset: 1)
                guard switcher.inputSelectionController.rowsWithinOneKey.contains(to) else {
                    continue
                }
                let before = state()
                preparation.drawNeighbor(to)
                try expect(state() == before, "drawing in advance should change nothing for anybody else")

                if movesOn {
                    // The next row starts at the same place, if nobody has been there yet.
                    switcher.inputSelectionController.selectSwitcherItem(offset: 1)
                }
                press(to, desktopsFollow)
                let context = "from \(switcher.rows[from].configuration.name) to \(switcher.rows[to].configuration.name)"
                try expect(preparation.showNeighbor(), "\(context): it should be there already")
                try expectToStayTheSame("\(context), desktops follow: \(desktopsFollow), moves on: \(movesOn)")
            }
        }
    }
}

/// Without really changing desktops.
private func press(_ row: Int, _ desktopsFollow: Bool) {
    switcher.inputSelectionController.select(rowAt: row)
    if desktopsFollow, switcher.rows[row].isCollection {
        app.settings.selectedConfigurationID = switcher.rows[row].configuration.id
    }
}

private func state() -> [String] {
    [
        "\(switcher.selectedCollectionIndex) \(switcher.selectedIndex)",
        "\(String(describing: switcher.returnCollectionIndexBeforeEverywhere))",
        "\(switcher.selectedIndexByCollectionID.map { "\($0): \($1)" }.sorted())",
        "\(switcher.items.map(\.id))",
        "\(String(describing: app.settings.selectedConfigurationID))"
    ]
}

func testARestingSwitcherKeepsWhatItOpensWith() throws {
    try withSwitcher {
        let next = try require(switcher.rows.firstIndex { $0.configuration.id == study.id }, "Study should be there")
        switcher.renderingController.renderSwitcherItems()
        preparation.drawNeighbor(next)
        switcher.renderer.display()
        let neighbor = try require(switcher.renderer.readyScene(for: study.id), "it is one key away")
        let others = neighbor.tilesByRowIndex.values.joined().flatMap(\.pictures)
        preparation.drawOpening()
        let opening = try look()

        preparation.rest()
        let scene = try require(switcher.renderer.scene, "the opening should still be there")
        let shown = scene.tilesByRowIndex.values.joined().flatMap(\.pictures)
        try expect(!shown.isEmpty && !shown.contains(where: isResting), "macOS should not take what is on the screen next")
        try expect(neighbor.view.superview == nil, "nobody needs these views for now")
        let hidden = others.filter { other in !shown.contains { $0 === other } }
        try expect(!hidden.isEmpty && hidden.allSatisfy(isResting), "macOS may take the other pictures")

        hidden.forEach(takeMemory)
        try expect(preparation.useOpening(), "nothing has changed")
        try expect(try look() == opening, "the switcher should open as if it had never rested")
        preparation.drawNeighbor(next)
        switcher.renderer.display()
        let again = try require(switcher.renderer.readyScene(for: study.id), "it is one key away again")
        let drawn = again.tilesByRowIndex.values.joined().flatMap(\.pictures)
        try expect(drawn.count == others.count, "each icon and each name should be there again")
        try expect(!drawn.contains(where: isResting), "with a picture that stays")
    }
}

func testAChangeForgetsTheRowsOneKeyAway() throws {
    try withSwitcher {
        let next = try require(switcher.rows.firstIndex { $0.configuration.id == study.id }, "Study should be there")
        switcher.renderingController.renderSwitcherItems()
        preparation.drawNeighbor(next)
        switcher.placementSnapshotController.cachedSnapshot = snapshot(shiftedBy: 1)
        switcher.renderingController.renderSwitcherItems()
        switcher.inputSelectionController.select(rowAt: next)
        try expect(!preparation.showNeighbor(), "it still shows where the windows were before")
    }
}

func testAClosedSwitcherGivesThePasswordFieldBack() throws {
    let usual = switcher.focus, panel = try require(switcher.renderer.panel, "the switcher should have a window")
    var timesOn = 0
    switcher.focus = SwitcherFocus(
        secureInput: SwitcherFocus.SecureInput(isOn: { true }, turnOn: { timesOn += 1 }, turnOff: { timesOn -= 1 }),
        activate: {}
    )
    // Nobody at this Mac should see it.
    (panel.alphaValue, panel.ignoresMouseEvents, panel.animationBehavior) = (0, true, .none)
    defer {
        (panel.alphaValue, panel.ignoresMouseEvents, panel.animationBehavior) = (1, false, .default)
        switcher.focus = usual
    }
    try withSwitcher {
        switcher.renderingController.showSwitcherPanel()
        try expect(panel.isVisible && timesOn == 1, "macOS refuses the focus otherwise")
        switcher.activationController.hideWindowSwitcher(restoreFocus: false)
        try expect(!panel.isVisible && timesOn == 0, "the next app should not find secure input turned on")
    }
}

func testOnlyVisibleRowsReactToThePointer() throws {
    func check(visible: SwitcherScene, hidden: SwitcherScene) throws {
        let overlay = try require(switcher.renderer.overlayView, "the switcher should have its views")
        for tile in visible.tilesByRowIndex.values.joined() {
            let middle = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: overlay)
            try expect(overlay.hitTest(middle) === tile, "a click belongs to the visible app")
        }
        let areas = hidden.tilesByRowIndex.values.joined().flatMap(\.trackingAreas)
        try expect(areas.isEmpty, "nobody can point at what is not there")
        try expect(hidden.view.accessibilityChildren()?.isEmpty == true, "or hear of it")
    }
    try withSwitcher {
        switcher.renderingController.renderSwitcherItems()
        let first = try require(switcher.renderer.scene, "Work should be there")
        let next = try require(switcher.rows.firstIndex { $0.configuration.id == study.id }, "Study should be there")
        preparation.drawNeighbor(next)
        let second = try require(switcher.renderer.readyScene(for: study.id), "it is one key away")
        try check(visible: first, hidden: second)

        switcher.inputSelectionController.select(rowAt: next)
        try expect(preparation.showNeighbor(), "it is drawn")
        switcher.renderingController.renderSwitcherItems()
        try expect(switcher.renderer.scene === second, "nothing has to be drawn in another place")
        try check(visible: second, hidden: first)
    }
}
