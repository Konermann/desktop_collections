import AppKit

private let app = testApp

/// The real view in a window that nobody sees. There, everything is at its place at once.
final class BubblesStage {
    static let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["left": 1], colorNumber: 0)
    static let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: ["left": 2], colorNumber: 1)

    let model = app.collectionsPageModel
    let view: BubblesView
    private let window: NSWindow

    init(collections: [DesktopConfiguration]) {
        _ = NSApplication.shared
        app.displays = [display("left")]
        let (work, study) = (Self.work, Self.study)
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

    func key(_ keyCode: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
        ), "expected a key")
    }

    func press(_ keyCode: UInt16, _ characters: String = "", _ modifiers: NSEvent.ModifierFlags = []) throws {
        view.keyDown(with: try key(keyCode, characters, modifiers))
        update()
    }

    func names(in bubble: BubbleID) -> [String] {
        model.content.apps(in: bubble).map(\.app.name)
    }
}

func withStage(collections: [DesktopConfiguration] = [BubblesStage.work, BubblesStage.study], _ test: (BubblesStage) throws -> Void) throws {
    let stage = BubblesStage(collections: collections)
    defer { stage.close() }
    try test(stage)
}
