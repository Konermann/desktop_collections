import AppKit

private let app = testApp
private let work = BubblesStage.work
private let study = BubblesStage.study

func testBubblesStayWhereSomebodyPutsThem() throws {
    try withStage { stage in
        let workID = BubbleID.collection(work.id), studyID = BubbleID.collection(study.id)
        func middles() throws -> [CGPoint] {
            try stage.model.content.bubbles.map { try stage.middle(of: .bubble($0.id)) }
        }
        func isNear(_ first: [CGPoint], _ second: [CGPoint]) -> Bool {
            first.count == second.count && zip(first, second).allSatisfy { $0.distance(to: $1) < 0.1 }
        }
        func menuTitles(of element: BubbleScene.Element?) -> [String] {
            BubbleMenu.menu(for: element, stage.model)?.items.map(\.title) ?? []
        }
        let automatic = try middles()
        try expect(menuTitles(of: nil).isEmpty, "there is nothing to arrange at first")

        let goal = try stage.middle(of: .bubble(workID))
        let title = try stage.middle(of: .title(studyID)), middle = try stage.middle(of: .bubble(studyID))
        try stage.pull(.title(studyID), to: title.moved(x: 40, y: 0))
        try expect(app.switcherPageModel.preview.help == BubbleHint.whileCarried, "it should say that the order stays")
        stage.view.keyDown(with: try stage.key(53, "\u{1b}"))
        try expect(app.settings.bubblePlaces == nil && isNear(try middles(), automatic), "Escape should put the bubble back")

        try stage.drag(.title(studyID), to: goal.moved(x: title.x - middle.x, y: title.y - middle.y))
        let own = try middles()
        try expect(own[1].distance(to: goal) < 3, "the bubble should stay where it has been dropped, not at \(own[1])")
        try expect(own[0].distance(to: goal) > 100, "the other one should make room")
        try expect(app.settings.configurations.map(\.name) == ["Work", "Study"], "the order has nothing to do with places")
        try expect(app.settings.bubblePlaces?.places.count == stage.model.content.bubbles.count, "from now on, all have a place")

        // The next time that somebody opens the page.
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 830, height: 440), styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let next = BubblesView(model: stage.model)
        window.contentView = next
        next.update()
        let frames = stage.model.content.bubbles.compactMap { next.frame(of: .bubble($0.id)) }
        try expect(isNear(frames.map { CGPoint(x: $0.midX, y: $0.midY) }, own), "everything should be there again")

        stage.model.move(work.id, by: 1)
        stage.update()
        try expect(stage.model.content.bubbles.map(\.id).prefix(2) == [studyID, workID], "the order should change")
        try expect(isNear(try [1, 0].map { try middles()[$0] }, Array(own.prefix(2))), "but the bubbles stay where they are")
        stage.model.move(work.id, by: -1)
        stage.update()

        try expect(menuTitles(of: nil) == ["Arrange Automatically"], "there should be a way back")
        try expect(menuTitles(of: .title(workID)).contains("Arrange Automatically"), "a collection should offer it as well")
        stage.pause()
        stage.model.arrangeAutomatically()
        stage.update()
        try expect(app.settings.bubblePlaces == nil && isNear(try middles(), automatic), "the app should arrange them again")
        stage.undo()
        try expect(isNear(try middles(), own), "it should be possible to undo that")
        stage.undo()
        try expect(app.settings.bubblePlaces == nil && isNear(try middles(), automatic), "and the drag before it")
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
        let places = chosen(["quickAccess": (0.5, 0.25), study.id.uuidString: (3, -1)])
        service.setBubblePlaces(chosen(["quickAccess": (0.5, 0.25), study.id.uuidString: (3, -1), other.uuidString: (0, 0), "new": (0, 0)]))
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
        try expect(app.settings.bubblePlaces?.places.keys.sorted() == ["quickAccess"], "the place should go with its collection")
        service.factoryReset(displays: app.displays, desktops: app.desktopSpaceIDByDisplayID)
        try expect(app.settings.bubblePlaces == nil, "the factory reset should clear everything")
    }
}
