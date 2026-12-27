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

    /// The bubbles that would take what is being dragged.
    var receivers: Set<BubbleID> {
        guard drag != nil, case .bubbles(let bubbles) = target else {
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
        view.follow(element, by: CGSize(width: point.x - pressed.start.x, height: point.y - pressed.start.y))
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
        keeps = !modifiers.isDisjoint(with: [.command, .option])
        target = view.target(at: point)
        if let id = draggedBubble {
            let place = placeForDraggedBubble(id, at: point)
            target = .bubbles(place.map { [.collection($0)] } ?? [])
            model.explain(place.flatMap { model.content[.collection($0)] }.map { "Takes the place of \($0.name)." })
            NSCursor.closedHand.set()
        }
        if let drop {
            model.explain(drop.explanation(in: model.content))
            (drop.isCopy ? NSCursor.dragCopy : drop.takesOut ? .disappearingItem : .closedHand).set()
        }
    }

    /// The other collection under the pointer. Only collections have an order.
    private func placeForDraggedBubble(_ id: BubbleID, at point: CGPoint) -> UUID? {
        guard id.collectionID != nil else {
            return nil
        }
        return view.bubbles(at: point).filter { $0 != id }.compactMap(\.collectionID).first
    }

    func release(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        defer { finish(at: point) }
        guard let drag else {
            if let pressed, view.element(at: point) == pressed.element {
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
        case .bubble(let id):
            if let moved = id.collectionID, case .bubbles(let bubbles) = target, let place = bubbles.first?.collectionID {
                model.move(moved, onto: place)
            }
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
        if drag != nil {
            NSCursor.arrow.set()
        }
        drag = nil
        pressed = nil
        target = .bubbles([])
        view.endFollowing()
        point.map(move)
    }

    private func click(_ element: BubbleScene.Element?) {
        switch element {
        case .menu(let id): view.showMenu(of: .menu(id))
        default: view.activate(element)
        }
    }
}
