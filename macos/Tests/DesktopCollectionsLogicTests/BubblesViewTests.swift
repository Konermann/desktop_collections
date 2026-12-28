import AppKit

private let app = testApp
private let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1], colorNumber: 0)
private let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: ["left": 2], colorNumber: 1)

/// The real view in a window that nobody sees. There, everything is at its place at once.
private final class Stage {
    let model = app.collectionsPageModel
    let view: BubblesView
    private let window: NSWindow

    init(collections: [DesktopConfiguration] = [work, study]) {
        _ = NSApplication.shared
        app.displays = [display("left")]
        app.settings = AppSettings(selectedConfigurationID: work.id, configurations: collections)
        app.settings.switcherCollectionApps = [
            work.id.uuidString: [known("editor", "Editor"), known("mail", "Mail")],
            study.id.uuidString: [known("reader", "Reader"), known("mail", "Mail")],
            AppCoordinator.switcherQuickAccessKey: [known("notes", "Notes")]
        ]
        app.settings.switcherBlocklist = [SwitcherBlockedApp(id: "helper", name: "Helper")]
        app.settings.automaticallyManageSpacesForCollections = false
        app.settingsWindowModel.selectTab(.collections)
        view = BubblesView(model: model)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 830, height: 440), styleMask: .titled, backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = view
        app.window = window
        model.showVisibleCollection()
        update()
        window.layoutIfNeeded()
    }

    func close() {
        app.window = nil
        app.settings.switcherCollectionApps = nil
        app.settings.switcherBlocklist = nil
        if model.showsHidden {
            model.toggleHidden()
        }
        app.appSettingsController.reload()
    }

    /// SwiftUI does this in the settings window.
    func update() {
        view.update()
    }

    /// Whatever comes afterwards can be undone on its own.
    func pause() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }

    func undo() {
        pause()
        window.undoManager?.undo()
        update()
    }

    func middle(of element: BubbleScene.Element) throws -> CGPoint {
        let frame = try require(view.frame(of: element), "expected \(element)")
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private func event(_ type: NSEvent.EventType, at point: CGPoint, clicks: Int = 1, _ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
        try require(NSEvent.mouseEvent(
            with: type, location: view.convert(point, to: nil), modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1
        ), "expected an event")
    }

    func point(at element: BubbleScene.Element) throws {
        view.mouseMoved(with: try event(.mouseMoved, at: try middle(of: element), []))
        update()
    }

    /// Without the end of the drag.
    func pull(_ element: BubbleScene.Element, to point: CGPoint) throws {
        view.mouseDown(with: try event(.leftMouseDown, at: try middle(of: element), []))
        view.mouseDragged(with: try event(.leftMouseDragged, at: point, []))
    }

    /// Another page takes its place.
    func leave() {
        window.contentView = nil
    }

    func click(_ element: BubbleScene.Element, clicks: Int = 1) throws {
        let point = try middle(of: element)
        view.mouseDown(with: try event(.leftMouseDown, at: point, clicks: clicks, []))
        view.mouseUp(with: try event(.leftMouseUp, at: point, clicks: clicks, []))
        update()
    }

    func drag(_ element: BubbleScene.Element, to point: CGPoint, _ modifiers: NSEvent.ModifierFlags = []) throws {
        let start = try middle(of: element)
        view.mouseDown(with: try event(.leftMouseDown, at: start, []))
        for step in 1...4 {
            let share = Double(step) / 4
            let between = CGPoint(x: start.x + (point.x - start.x) * share, y: start.y + (point.y - start.y) * share)
            view.mouseDragged(with: try event(.leftMouseDragged, at: between, modifiers))
        }
        view.mouseUp(with: try event(.leftMouseUp, at: point, modifiers))
        update()
    }

    func key(_ keyCode: UInt16, _ characters: String) throws -> NSEvent {
        try require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
        ), "expected a key")
    }

    func press(_ keyCode: UInt16, _ characters: String = "") throws {
        view.keyDown(with: try key(keyCode, characters))
        update()
    }

    func names(in bubble: BubbleID) -> [String] {
        model.content.apps(in: bubble).map(\.app.name)
    }
}

private func withStage(collections: [DesktopConfiguration] = [work, study], _ test: (Stage) throws -> Void) throws {
    let stage = Stage(collections: collections)
    defer { stage.close() }
    try test(stage)
}

func testDraggingAppsBetweenBubbles() throws {
    try withStage { stage in
        let workID = BubbleID.collection(work.id), studyID = BubbleID.collection(study.id)
        try stage.drag(.app("editor"), to: stage.middle(of: .title(studyID)))
        try expect(stage.names(in: studyID) == ["Editor", "Mail", "Reader"], "the app should move, got \(stage.names(in: studyID))")
        try expect(stage.names(in: workID) == ["Mail"], "the app should leave its old collection")
        try expect(stage.model.selectedID == studyID, "the switcher should show where the app is now")

        try stage.drag(.app("notes"), to: stage.middle(of: .title(workID)), .command)
        try expect(stage.names(in: workID) == ["Mail", "Notes"], "expected a copy, got \(stage.names(in: workID))")
        try expect(stage.names(in: .quickAccess) == ["Notes"], "with the key held down, the app stays there too")

        // Mail is where both collections overlap.
        try stage.drag(.app("editor"), to: stage.middle(of: .app("mail")).moved(x: 4, y: 30))
        try expect(stage.names(in: workID).contains("Editor") && stage.names(in: studyID).contains("Editor"), "the app should be in both")

        try stage.drag(.app("reader"), to: CGPoint(x: 3, y: 3))
        try expect(stage.model.content.app("reader") == nil, "an app that is dropped beside all bubbles is taken out")
        stage.undo()
        try expect(stage.names(in: studyID).contains("Reader"), "it should be possible to undo that")
    }
}

func testHiddenAppsStayAside() throws {
    try withStage { stage in
        try expect(stage.model.hiddenCount == 1 && stage.model.content[.hidden] == nil, "hidden apps are only a number at first")
        let button = try require(
            stage.view.subviews.compactMap { $0 as? NSButton }.first { $0.title == "Hidden: 1" }, "expected a button for them"
        )
        try stage.drag(.app("reader"), to: CGPoint(x: button.frame.midX, y: button.frame.midY))
        try expect(stage.model.hiddenCount == 2 && stage.model.content.app("reader") == nil, "the button should take the app")

        button.performClick(nil)
        stage.update()
        try expect(stage.names(in: .hidden) == ["Helper", "Reader"], "the bubble should show both, got \(stage.names(in: .hidden))")
        try stage.drag(.app("reader"), to: CGPoint(x: 3, y: 3))
        try expect(
            stage.names(in: .collection(study.id)).contains("Reader"), "an app that is no longer hidden is where it was before"
        )
        button.performClick(nil)
        stage.update()
        try expect(stage.model.content[.hidden] == nil, "the bubble should go again")

        try stage.click(.app("reader"))
        stage.model.appSettings.setPlace(.hidden, of: try require(stage.model.openApp, "expected its options"), isOn: true)
        try expect(stage.model.openAppID == nil, "the options of an app that is no longer there should close")
    }
}

func testUndoWhileTheOptionsOfAnAppAreOpen() throws {
    try withStage { stage in
        let studyID = BubbleID.collection(study.id)
        try stage.click(.app("reader"))
        let reader = try require(stage.model.openApp, "expected its options")
        stage.model.appSettings.setPlace(.collection(study.id), of: reader, isOn: false)
        stage.update()
        try expect(stage.names(in: .unsorted) == ["Reader"], "the app should stay visible while its options are open")
        stage.undo()
        try expect(stage.model.openApp?.places == [.collection(study.id)], "the options should show where it is again")
        try expect(stage.names(in: studyID) == ["Mail", "Reader"], "it should be there once, got \(stage.names(in: studyID))")
        try expect(stage.names(in: .unsorted).isEmpty, "and nowhere else, got \(stage.names(in: .unsorted))")
    }
}

func testAnotherPageStartsFresh() throws {
    try withStage { stage in
        let preview = app.switcherPageModel.preview
        try stage.click(.title(.collection(study.id)))
        try stage.point(at: .app("reader"))
        try expect(preview.help != nil, "the page should explain what is under the pointer")

        app.settingsWindowModel.selectTab(.appSwitcher)
        app.settingsWindowCoordinator.refreshSelectedPage()
        stage.leave()
        try expect(preview.help == nil, "the other page should not go on explaining it")
        stage.model.refresh()
        try expect(preview.focus == nil, "the other page shows how the switcher would open now")
        app.settingsWindowModel.selectTab(.collections)
        stage.model.refresh()
        try expect(preview.focus == .collection(study.id), "and this one what has been selected here")
    }
}

func testADragWithoutAnEnd() throws {
    try withStage { stage in
        let studyID = BubbleID.collection(study.id)
        try stage.pull(.app("editor"), to: stage.middle(of: .title(studyID)))
        try stage.click(.title(studyID))
        try expect(stage.names(in: studyID) == ["Mail", "Reader"], "the next click must not drop the app")
        try expect(stage.model.selectedID == studyID, "it is a click like any other")

        try stage.pull(.app("editor"), to: stage.middle(of: .title(studyID)))
        stage.leave()
        try expect(stage.names(in: studyID) == ["Mail", "Reader"], "an app should not move because the page goes away")
    }
}

func testClicksOnBubbles() throws {
    try withStage { stage in
        let studyID = BubbleID.collection(study.id)
        try stage.click(.title(studyID))
        try expect(stage.model.selectedID == studyID, "a click should show the collection in the switcher")
        try expect(app.settings.selectedConfigurationID == work.id, "but nobody wants to change desktops here")
        try expect(app.switcherPageModel.preview.focus == studyID, "the preview should follow")

        try stage.click(.title(studyID), clicks: 2)
        try expect(stage.model.renamedID == study.id, "a double click should change the name")
        stage.model.renamedID = nil

        try stage.click(.app("notes"))
        let notes = try require(stage.model.openApp, "a click should open the options of the app")
        try expect(notes.name == "Notes" && !notes.opensWindowPerCollection, "expected Notes with one window, got \(notes.name)")
        stage.model.appSettings.setOpensWindowPerCollection(true, for: notes)
        try expect(stage.model.openApp?.opensWindowPerCollection == true, "the options should show what has been chosen")
        try stage.click(.addButton(.quickAccess))
        try expect(stage.model.addingID == .quickAccess && stage.model.openApp == nil, "the button should open the list of apps")
        stage.model.addingID = nil

        try expect(!stage.model.canMove(work.id, by: -1) && stage.model.canMove(work.id, by: 1), "it is the first one")
        stage.model.move(work.id, by: 1)
        try expect(app.settings.configurations.map(\.name) == ["Study", "Work"], "the menu should change the order")
    }
}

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

/// An app on its way from the Finder.
private final class FinderDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard.withUniqueName()
    let draggingLocation: NSPoint
    let draggingDestinationWindow: NSWindow? = nil
    let draggingSourceOperationMask = NSDragOperation.copy
    let draggedImageLocation = NSPoint.zero
    let draggedImage: NSImage? = nil
    let draggingSource: Any? = nil
    let draggingSequenceNumber = 1
    let springLoadingHighlight = NSSpringLoadingHighlight.none
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1

    init(of url: URL, to point: CGPoint, in view: NSView) {
        draggingLocation = view.convert(point, to: nil)
        super.init()
        draggingPasteboard.writeObjects([url as NSURL])
    }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}

func testAppsComeFromTheFinder() throws {
    let bundle = try makeApplicationBundle(
        "Painter", identifier: "org.example.painter", schemes: [], in: AppPaths.support.appendingPathComponent("Finder", isDirectory: true)
    )
    runningTestApps = [TestApplication(path: bundle.path, processIdentifier: 900_003)]
    app.appSettingsController.reload()
    defer {
        runningTestApps = []
        app.appSettingsController.reload()
    }
    try withStage { stage in
        let studyID = BubbleID.collection(study.id)
        let title = try stage.middle(of: .title(studyID))
        let beside = FinderDrag(of: bundle, to: CGPoint(x: 3, y: 3), in: stage.view)
        let onStudy = FinderDrag(of: bundle, to: title, in: stage.view)
        let document = FinderDrag(of: bundle.appendingPathComponent("Contents/Info.plist"), to: title, in: stage.view)

        try expect(stage.view.draggingEntered(document).isEmpty, "a document has no place here")
        try expect(!stage.view.performDragOperation(document), "nothing should happen with it")
        try expect(stage.view.draggingEntered(beside).isEmpty, "an app cannot be dropped beside the bubbles")
        try expect(stage.view.draggingUpdated(onStudy) == .copy, "a bubble should take it")
        stage.view.draggingExited(onStudy)
        try expect(stage.model.content.app("Painter") == nil && stage.names(in: studyID).count == 2, "it went away again")

        try expect(stage.view.draggingEntered(onStudy) == .copy && stage.view.performDragOperation(onStudy), "it should be dropped")
        stage.update()
        try expect(stage.names(in: studyID) == ["Mail", "Painter", "Reader"], "got \(stage.names(in: studyID))")
    }
}

func testNewCollectionsTakeADroppedApp() throws {
    try withStage { stage in
        let button = try require(
            stage.view.subviews.compactMap { $0 as? NSButton }.first { $0.title == "New Collection" }, "expected a button"
        )
        try stage.drag(.app("editor"), to: CGPoint(x: button.frame.midX, y: button.frame.midY))
        let added = try require(app.settings.configurations.last, "expected a collection")
        try expect(app.settings.configurations.count == 3 && added.colorNumber == 2, "it should have a color that no other one has")
        try expect(stage.names(in: .collection(added.id)) == ["Editor"], "the app should be in it")
        try expect(stage.model.renamedID == added.id, "it needs a name first")
        stage.model.renamedID = nil

        stage.model.remove(study.id)
        try expect(app.settings.configurations.map(\.colorNumber) == [0, 1, 2], "a collection with apps needs an answer first")
        stage.model.ask = { _, answer in answer(0) }
        stage.model.remove(study.id)
        stage.model.add()
        try expect(app.settings.configurations.map(\.colorNumber) == [0, 2, 1], "the others should keep their colors")
        try expect(stage.model.content.bubbles.count == 5, "the page should show them")
    }
}

func testBubblesWithTheKeyboard() throws {
    try withStage { stage in
        try expect(stage.view.window?.makeFirstResponder(stage.view) == true, "the bubbles should take the keyboard")
        try stage.press(124)
        // Without a pointer, the first key only shows where the keyboard is: at the selected bubble.
        try stage.press(36, "\r")
        try expect(stage.model.renamedID == work.id, "Return should change the name, as in the Finder")
        stage.model.renamedID = nil
        stage.update()
        try expect(stage.view.window?.firstResponder === stage.view, "the bubbles should get the keyboard back")

        try stage.press(125)
        try stage.press(125)
        try stage.press(49, " ")
        let first = try require(stage.model.openApp, "Space should open the app below the name")
        try expect(["Editor", "Mail"].contains(first.name), "expected an app of the collection, got \(first.name)")
        stage.model.openAppID = nil
        try stage.press(51, "\u{7f}")
        try expect(!stage.names(in: .collection(work.id)).contains(first.name), "Delete should take the app out")

        try stage.press(49, " ")
        let next = try require(stage.model.openApp, "the keyboard should go on to the app beside it")
        try expect(stage.names(in: .collection(work.id)) == [next.name], "that should be the other one, got \(next.name)")
        stage.model.openAppID = nil
        try stage.press(51, "\u{7f}")
        try stage.press(36, "\r")
        try expect(stage.model.renamedID == work.id, "without any app, the name is next")
        stage.model.renamedID = nil
    }
}

func testBubblesTellVoiceOverWhatTheyShow() throws {
    try withStage { stage in
        let groups = try require(stage.view.accessibilityChildren(), "expected elements").compactMap { $0 as? NSAccessibilityElement }
        try expect(
            groups.compactMap { $0.accessibilityLabel() }.prefix(2) == ["Work, you are here", "Study"],
            "the collections should come first, got \(groups.map { $0.accessibilityLabel() ?? "" })"
        )
        let labels = groups[0].accessibilityChildren()?.compactMap { ($0 as? NSAccessibilityElement)?.accessibilityLabel() }
        try expect(
            labels == ["Show Work in the switcher", "Editor", "Mail, also in Study", "Add an app to Work"],
            "got \(String(describing: labels))"
        )
        let buttons = (stage.view.accessibilityChildren() ?? []).suffix(2).compactMap { $0 as? NSAccessibilityProtocol }
        let titles = buttons.map { $0.accessibilityTitle() ?? "" }
        try expect(titles == ["New Collection", "Hidden: 1"], "the buttons should come last, got \(titles)")
        try expect(buttons.map { $0.accessibilityRole() } == [.button, .checkBox], "one of them is on or off")
    }
    try withStage { stage in
        // VoiceOver remembers an element, but does not keep it.
        weak var first: NSAccessibilityElement?
        autoreleasepool {
            first = stage.view.accessibilityChildren()?.first as? NSAccessibilityElement
        }
        try expect(first?.accessibilityLabel() == "Work, you are here", "an element should live as long as what it stands for")
        try expect(first?.accessibilityFrame().isEmpty == false, "it should know its place")
        stage.model.rename(work.id, to: "Office")
        stage.update()
        let renamed = stage.view.accessibilityChildren()?.first as? NSAccessibilityElement
        try expect(renamed?.accessibilityLabel() == "Office, you are here", "it should tell the new name")
    }
}

func testTooltipsTellTheWholeName() throws {
    try withStage { stage in
        func toolTip(at point: CGPoint) -> String {
            stage.view.view(stage.view, stringForToolTip: 0, point: point, userData: nil)
        }
        try expect(toolTip(at: stage.middle(of: .app("mail"))) == "Mail", "an app should tell its name")
        try expect(toolTip(at: CGPoint(x: 3, y: 3)).isEmpty, "there is nothing to tell beside the bubbles")
    }
}

func testHintsSayWhatADropDoes() throws {
    try withStage { stage in
        let content = stage.model.content
        let workID = BubbleID.collection(work.id), studyID = BubbleID.collection(study.id)
        func drop(_ id: String, _ target: BubbleTarget, keeps: Bool = false) throws -> BubbleDrop {
            BubbleDrop(app: try require(content.app(id), "expected \(id)"), target: target, keeps: keeps)
        }
        func check(_ drop: BubbleDrop, _ label: String, _ explanation: String) throws {
            try expect(drop.label(in: content) == label, "expected \(label), got \(drop.label(in: content))")
            try expect(drop.explanation(in: content) == explanation, "got \(drop.explanation(in: content))")
        }
        try check(drop("editor", .bubbles([studyID])), "Study", "Moves Editor to Study. Hold ⌘ to keep it in Work too.")
        try check(drop("editor", .bubbles([studyID]), keeps: true), "Work + Study", "Editor is then in Work and Study.")
        try check(drop("mail", .bubbles([])), "Take out", "Takes Mail out of Work and Study.")
        try check(drop("editor", .bubbles([workID])), "Work", "Editor stays in Work.")
        try check(drop("editor", .bubbles([.hidden])), "Hide", "The switcher never shows Editor.")
        try check(drop("editor", .newCollection), "New collection", "Makes a new collection with Editor.")
        try expect(try drop("editor", .bubbles([studyID]), keeps: true).isCopy, "this should look like a copy")
        try expect(try !drop("mail", .bubbles([studyID]), keeps: true).isCopy, "the app is there already")
    }
}
