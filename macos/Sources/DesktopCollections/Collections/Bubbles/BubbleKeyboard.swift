import AppKit

/// Moves through the bubbles with the arrow keys and does with keys what the pointer does.
final class BubbleKeyboard {
    private unowned let view: BubblesView
    private let model: CollectionsPageModel
    private var focus: BubbleScene.Element?
    /// Somebody who uses the pointer does not need to see where the keyboard is.
    private var showsFocus = false

    init(view: BubblesView, model: CollectionsPageModel) {
        self.view = view
        self.model = model
    }

    var shownFocus: BubbleScene.Element? {
        showsFocus && isFocusThere ? focus : nil
    }

    /// An app can go away at any time.
    private var isFocusThere: Bool {
        switch focus {
        case .app(let id): model.content.app(id) != nil
        case .title(let id), .menu(let id), .addButton(let id), .bubble(let id): model.content[id] != nil
        case nil: false
        }
    }

    func hideFocus() {
        showsFocus = false
    }

    func didArrive(with event: NSEvent?) {
        showsFocus = event?.type == .keyDown
        if !isFocusThere {
            focus = model.selectedID.map(BubbleScene.Element.title)
        }
    }

    /// - Returns: Whether the key means something here.
    func handle(_ event: NSEvent, in scene: BubbleScene) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        // The key for menus since macOS 15. Until then it arrives here.
        if modifiers == .control, [36, 76].contains(event.keyCode) {
            shownFocus.map(view.showMenu)
            return true
        }
        guard modifiers.isEmpty else {
            return false
        }
        switch Int(event.keyCode) {
        case 123: move(x: -1, y: 0, in: scene)
        case 124: move(x: 1, y: 0, in: scene)
        case 125: move(x: 0, y: 1, in: scene)
        case 126: move(x: 0, y: -1, in: scene)
        case 49: shownFocus.map(view.activate)
        case 36, 76: activateWithReturn()
        case 51, 117: takeOut()
        default: return false
        }
        return true
    }

    /// The nearest element in a direction. Something beside the way counts as farther away.
    private func move(x: Double, y: Double, in scene: BubbleScene) {
        defer { showsFocus = true }
        guard showsFocus, let focus, let start = view.frame(of: focus) else {
            focus = isFocusThere ? focus : model.content.bubbles.first.map { .title($0.id) }
            return
        }
        let elements = scene.content.apps.map { BubbleScene.Element.app($0.id) } +
            scene.content.bubbles.flatMap { [.title($0.id), .addButton($0.id)] }
        let ways = elements.compactMap { element -> (element: BubbleScene.Element, cost: Double)? in
            guard element != focus, let frame = view.frame(of: element) else {
                return nil
            }
            let wayX = frame.midX - start.midX, wayY = frame.midY - start.midY
            let ahead = wayX * x + wayY * y
            let aside = abs(wayX * y) + abs(wayY * x)
            return ahead > 4 ? (element, ahead + 2.2 * aside) : nil
        }
        self.focus = ways.min { $0.cost < $1.cost }?.element ?? focus
    }

    /// Like in the Finder, Return changes a name.
    private func activateWithReturn() {
        if case .title(let id) = shownFocus, let collectionID = id.collectionID {
            model.renamedID = collectionID
        } else if let shownFocus {
            view.activate(shownFocus)
        }
    }

    private func takeOut() {
        guard case .app(let id) = shownFocus, let app = model.content.app(id) else {
            return
        }
        let bubble = model.content.bubbles.first { app.bubbles.contains($0.id) }?.id
        let position = bubble.flatMap { model.content.apps(in: $0).firstIndex { $0.id == id } }
        model.drop(app.app, on: [], keeps: false)
        guard !isFocusThere, let bubble, let position else {
            return
        }
        let others = model.content.apps(in: bubble)
        focus = others.isEmpty ? .title(bubble) : .app(others[min(position, others.count - 1)].id)
    }
}
