import AppKit

/// What the pointer does with the bubbles: it points at something, clicks it, or drags an app or a bubble.
final class BubblePointer {
    private enum Drag {
        case app(BubbleContent.App)
        case bubble(BubbleID)
    }

    /// A click may move this far.
    private static let clickWay = 3.0

    private unowned let view: BubblesView
    private let model: CollectionsPageModel
    /// Nothing while the pointer is somewhere else.
    private(set) var position: CGPoint?
    private(set) var pointedAt: BubbleScene.Element?
    private var pressed: (element: BubbleScene.Element?, start: CGPoint)?
    private var drag: Drag?
    private var keeps = false
    private(set) var target = BubbleTarget.bubbles([])
    /// What the pointer looks like during a drag.
    private var cursor: NSCursor?

    init(view: BubblesView, model: CollectionsPageModel) {
        self.view = view
        self.model = model
    }

    var isDragging: Bool {
        drag != nil
    }

    var draggedApp: BubbleContent.App? {
        if case .app(let app) = drag { app } else { nil }
    }

    var draggedBubble: BubbleID? {
        if case .bubble(let id) = drag { id } else { nil }
    }

    /// What would happen to the dragged app right now.
    var drop: BubbleDrop? {
        draggedApp.map { BubbleDrop(app: $0, target: target, keeps: keeps) }
    }

    /// The bubbles that would take the dragged app.
    var receivers: Set<BubbleID> {
        guard draggedApp != nil, case .bubbles(let bubbles) = target else {
            return []
        }
        return bubbles
    }

    // MARK: Pointing

    func move(to point: CGPoint) {
        position = point
        pointedAt = view.element(at: point)
        model.explain(BubbleHint.text(for: pointedAt, in: model.content))
    }

    /// A bubble that swings can leave the pointer, or come to it.
    /// - Returns: Whether something else is under the pointer now.
    func lookAgain() -> Bool {
        guard pressed == nil, drag == nil, let position, view.element(at: position) != pointedAt else {
            return false
        }
        move(to: position)
        return true
    }

    func leave() {
        guard drag == nil else {
            return
        }
        position = nil
        pointedAt = nil
        model.explain(nil)
    }

    /// When the page goes away.
    func stop() {
        position = nil
        cancel()
        leave()
    }

    // MARK: Pressing

    func press(at point: CGPoint, clickCount: Int) {
        if isDragging {
            // Its end got lost, for example because a message appeared.
            cancel()
        }
        move(to: point)
        pressed = (pointedAt, point)
        if clickCount == 2, case .title(let id) = pointedAt, let collectionID = id.collectionID {
            pressed = nil
            model.renamedID = collectionID
        }
    }

    func drag(to point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard let pressed else {
            return
        }
        if drag == nil {
            guard point.distance(to: pressed.start) > Self.clickWay else {
                return
            }
            start(with: pressed.element)
        }
        guard let element = pressed.element, drag != nil else {
            return
        }
        position = point
        view.carry(element, by: CGSize(width: point.x - pressed.start.x, height: point.y - pressed.start.y))
        update(at: point, modifiers: modifiers)
    }

    private func start(with element: BubbleScene.Element?) {
        switch element {
        case .app(let id):
            drag = model.content.app(id).map(Drag.app)
            model.openAppID = nil
        case .title(let id), .bubble(let id):
            drag = .bubble(id)
        case .addButton, .menu, nil:
            pressed = nil
        }
        pointedAt = nil
    }

    /// Also for a key that goes down or up during a drag.
    func update(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard let app = draggedApp else {
            model.explain(BubbleHint.whileCarried)
            show(.closedHand)
            return
        }
        keeps = !modifiers.isDisjoint(with: [.command, .option])
        target = view.target(at: point)
        let drop = BubbleDrop(app: app, target: target, keeps: keeps)
        model.explain(drop.explanation(in: model.content))
        show(drop.isCopy ? .dragCopy : drop.takesOut ? .disappearingItem : .closedHand)
    }

    /// A pointer with a color or size of its own is drawn again each time that somebody sets it.
    private func show(_ cursor: NSCursor) {
        if cursor != self.cursor {
            self.cursor = cursor
            cursor.set()
        }
    }

    func release(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        defer { finish(at: point) }
        guard let drag else {
            // A drag would have started if the pointer had moved. What is below it may have moved a bit.
            if let pressed {
                click(pressed.element)
            }
            return
        }
        update(at: point, modifiers: modifiers)
        switch drag {
        case .app(let app):
            switch target {
            case .bubbles(let bubbles): model.drop(app.app, on: bubbles, keeps: keeps)
            case .newCollection: model.add(with: app.app, keeps: keeps)
            }
        case .bubble:
            view.dropBubble()
        }
    }

    func cancel() {
        finish(at: position)
    }

    /// An app that somebody drags here from the Finder. It never loses a place that it already has.
    func visit(with app: SettingsApp, at point: CGPoint) {
        drag = .app(BubbleContent.App(app: app, bubbles: []))
        update(at: point, modifiers: .command)
    }

    func endVisit(droppingAt point: CGPoint? = nil) {
        if let point {
            release(at: point, modifiers: .command)
        } else {
            cancel()
        }
        leave()
    }

    private func finish(at point: CGPoint?) {
        if cursor != nil {
            NSCursor.arrow.set()
        }
        cursor = nil
        drag = nil
        pressed = nil
        target = .bubbles([])
        view.endCarrying()
        point.map(move)
    }

    private func click(_ element: BubbleScene.Element?) {
        switch element {
        case .menu(let id): view.showMenu(of: .menu(id))
        default: view.activate(element)
        }
    }
}
