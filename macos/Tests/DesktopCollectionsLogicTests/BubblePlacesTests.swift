import AppKit

private let app = testApp
private let work = BubblesStage.work
private let study = BubblesStage.study

private func isNear(_ first: [CGPoint], _ second: [CGPoint]) -> Bool {
    first.count == second.count && zip(first, second).allSatisfy { $0.distance(to: $1) < 0.1 }
}

private extension BubblesStage {
    func middles() throws -> [CGPoint] {
        try model.content.bubbles.map { try middle(of: .bubble($0.id)) }
    }

    /// Where the bubbles are the next time that somebody opens the page.
    func nextMiddles() -> [CGPoint] {
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 830, height: 440), styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let next = BubblesView(model: model)
        window.contentView = next
        next.update()
        let frames = model.content.bubbles.compactMap { next.frame(of: .bubble($0.id)) }
        return frames.map { CGPoint(x: $0.midX, y: $0.midY) }
    }
}

func testBubblesStayWhereSomebodyPutsThem() throws {
    try withStage { stage in
        let workID = BubbleID.collection(work.id), studyID = BubbleID.collection(study.id)
        func menuTitles(of element: BubbleScene.Element?) -> [String] {
            BubbleMenu.menu(for: element, stage.model)?.items.map(\.title) ?? []
        }
        let automatic = try stage.middles()
        try expect(menuTitles(of: nil).isEmpty, "there is nothing to arrange at first")

        let goal = try stage.middle(of: .bubble(workID))
        let title = try stage.middle(of: .title(studyID)), middle = try stage.middle(of: .bubble(studyID))
        try stage.pull(.title(studyID), to: title.moved(x: 40, y: 0))
        try expect(app.switcherPageModel.preview.help == BubbleHint.whileCarried, "it should say that the order stays")
        stage.view.keyDown(with: try stage.key(53, "\u{1b}"))
        try expect(app.settings.bubblePlaces == nil && isNear(try stage.middles(), automatic), "Escape should put the bubble back")

        try stage.drag(.title(studyID), to: goal.moved(x: title.x - middle.x, y: title.y - middle.y))
        let own = try stage.middles()
        try expect(own[1].distance(to: goal) < 3, "the bubble should stay where it has been dropped, not at \(own[1])")
        try expect(own[0].distance(to: goal) > 100, "the other one should make room")
        try expect(app.settings.configurations.map(\.name) == ["Work", "Study"], "the order has nothing to do with places")
        try expect(app.settings.bubblePlaces?.places.count == stage.model.content.bubbles.count, "from now on, all have a place")

        try expect(isNear(stage.nextMiddles(), own), "everything should be there again")

        stage.model.move(work.id, by: 1)
        stage.update()
        try expect(stage.model.content.bubbles.map(\.id).prefix(2) == [studyID, workID], "the order should change")
        try expect(isNear(try [1, 0].map { try stage.middles()[$0] }, Array(own.prefix(2))), "but the bubbles stay where they are")
        stage.model.move(work.id, by: -1)
        stage.update()

        try expect(menuTitles(of: nil) == ["Arrange Automatically"], "there should be a way back")
        try expect(menuTitles(of: .title(workID)).contains("Arrange Automatically"), "a collection should offer it as well")
        stage.pause()
        stage.model.arrangeAutomatically()
        stage.update()
        try expect(app.settings.bubblePlaces == nil && isNear(try stage.middles(), automatic), "the app should arrange them again")
        stage.undo()
        try expect(isNear(try stage.middles(), own), "it should be possible to undo that")
        stage.undo()
        try expect(app.settings.bubblePlaces == nil && isNear(try stage.middles(), automatic), "and the drag before it")
    }
}

/// Right after the first drag, nothing but the drag itself knows where the bubbles were before.
func testTheFirstDragCanBeTakenBack() throws {
    try withStage { stage in
        let automatic = try stage.middles()
        for goal in [CGPoint(x: 700, y: 330), CGPoint(x: 120, y: 90)] {
            try stage.drag(.title(.collection(study.id)), to: goal)
            try expect(!isNear(try stage.middles(), automatic), "the bubble should move")
            stage.undo()
            try expect(isNear(try stage.middles(), automatic), "undo should bring back \(automatic), got \(try stage.middles())")
        }
        try stage.drag(.title(.quickAccess), to: CGPoint(x: 150, y: 300))
        try stage.drag(.title(.collection(work.id)), to: CGPoint(x: 600, y: 100))
        stage.model.arrangeAutomatically()
        stage.update()
        try expect(isNear(try stage.middles(), automatic), "the app should arrange them like before")
    }
}

func testBubblesMoveWithoutAPointer() throws {
    try withStage { stage in
        let preview = app.switcherPageModel.preview
        let automatic = try stage.middles()
        try expect(stage.view.window?.makeFirstResponder(stage.view) == true, "the bubbles should take the keyboard")
        try stage.press(124, "", .option)
        try expect(app.settings.bubblePlaces == nil, "nobody knows yet which bubble that would be")
        try stage.press(124)
        try expect(
            preview.help == "Space shows Work in the switcher. Option with an arrow key moves it. Return renames it.",
            "the page should say what the keys do, not \(preview.help ?? "nothing")"
        )
        try stage.press(124, "", .option)
        let own = try stage.middles()
        try expect(abs(own[0].x - automatic[0].x - 30) < 0.1, "Work should go to the right, from \(automatic[0]) to \(own[0])")
        try expect(isNear(stage.nextMiddles(), own), "everything should be there again")
        stage.undo()
        try expect(isNear(try stage.middles(), automatic), "undo should bring it back")

        // Down to the app below the name. It belongs into a bubble, so it does not move.
        try stage.press(125)
        try expect(preview.help == "Space opens the options of Editor. Delete takes it out.", "got \(preview.help ?? "nothing")")
        try stage.press(124, "", .option)
        try expect(app.settings.bubblePlaces == nil, "only the bubble itself should move")

        let group = stage.view.accessibilityChildren()?.first as? NSAccessibilityElement
        let title = try require(group?.accessibilityChildren()?.first as? NSAccessibilityElement, "expected the name of a bubble")
        let actions = title.accessibilityCustomActions() ?? []
        try expect(actions.map(\.name) == ["Move left", "Move right", "Move up", "Move down"], "VoiceOver should offer the same")
        try expect(actions[1].handler?() == true && isNear(try stage.middles(), own), "and do the same")
    }
}

func testUnsortedAppsHaveAPlaceAsWell() throws {
    try withStage { stage in
        runningTestApps = [TestApplication(path: "/Applications/Terminal.app", processIdentifier: 920_104)]
        app.switcherCoordinator.discoveryController.runningApplications.refresh()
        defer {
            runningTestApps = []
            app.switcherCoordinator.discoveryController.runningApplications.refresh()
        }
        func show() {
            stage.model.refresh()
            stage.update()
        }
        show()
        try expect(stage.names(in: .unsorted) == ["Terminal"], "a running app should be there, got \(stage.names(in: .unsorted))")
        try stage.drag(.title(.unsorted), to: CGPoint(x: 400, y: 120))
        let own = try stage.middles()
        try expect(isNear(stage.nextMiddles(), own), "all bubbles should be there again")

        // It goes, and comes back.
        let others = Array(own.dropLast())
        runningTestApps = []
        app.switcherCoordinator.discoveryController.runningApplications.refresh()
        show()
        try expect(isNear(try stage.middles(), others), "the others should not notice")
        try expect(app.settings.bubblePlaces?.places["unsorted"] != nil, "its place should wait for it")
        try stage.drag(.title(.searchOnly), to: CGPoint(x: 400, y: 120))
        try expect(app.settings.bubblePlaces?.places["unsorted"] == nil, "until somebody arranges the others without it")
    }
}

func testPlacesOfBubblesAreSaved() throws {
    let other = UUID()
    var settings = AppSettings(selectedConfigurationID: work.id, configurations: [work, study])
    try expect(!String(decoding: JSONEncoder().encode(settings), as: UTF8.self).contains("bubblePlaces"), "usually there are none")
    settings = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
    try expect(settings.bubblePlaces == nil, "files from older versions have none either")

    try withStage { stage in
        let service = app.settingsService
        func chosen(_ places: [String: (Double, Double)]) -> BubblePlaces {
            BubblePlaces(places: places.mapValues { .init(x: $0, y: $1) }, appSize: 0.1)
        }
        let places = chosen(["quickAccess": (0.5, 0.25), "unsorted": (0.1, 0.9), study.id.uuidString: (3, -1)])
        var changed = places
        changed.places[other.uuidString] = .init(x: 0, y: 0)
        changed.places["new"] = .init(x: 0, y: 0)
        service.setBubblePlaces(changed)
        try expect(app.settings.bubblePlaces == places, "only bubbles that there are should have a place")
        let saved = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(app.settings))
        try expect(saved.bubblePlaces == places, "the file should keep them")

        stage.model.refresh()
        let shown = [BubbleID.quickAccess: CGPoint(x: 0.5, y: 0.25), .collection(study.id): CGPoint(x: 1, y: 0)]
        try expect(stage.model.places.middles == shown, "a place from a changed file should still be inside, got \(stage.model.places)")
        stage.update()
        for bubble in stage.model.content.bubbles {
            let frame = try require(stage.view.frame(of: .bubble(bubble.id)), "expected \(bubble.name)")
            try expect(stage.view.bounds.contains(frame), "\(bubble.name) should be inside the page, but is at \(frame)")
        }

        service.resetPreferences()
        try expect(app.settings.bubblePlaces == places, "resetting the settings should not touch the collections")
        try service.removeConfiguration(at: 1)
        try expect(app.settings.bubblePlaces?.places.keys.sorted() == ["quickAccess", "unsorted"], "the place should go with its collection")
        service.factoryReset(displays: app.displays, desktops: app.desktopSpaceIDByDisplayID)
        try expect(app.settings.bubblePlaces == nil, "the factory reset should clear everything")
    }
}
