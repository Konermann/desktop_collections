import AppKit

/// Moves through the bubbles with the arrow keys and does with keys what the pointer does.
final class BubbleKeyboard {
    private static let arrowKeys: [UInt16: SIMD2<Double>] = [123: [-1, 0], 124: [1, 0], 125: [0, 1], 126: [0, -1]]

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
        if showsFocus {
            showsFocus = false
            explainFocus()
        }
    }

    func didArrive(with event: NSEvent?) {
        showsFocus = event?.type == .keyDown
        if !isFocusThere {
            focus = model.selectedID.map(BubbleScene.Element.title)
        }
        if showsFocus {
            explainFocus()
        }
    }

    /// Says what the keys do.
    private func explainFocus() {
        model.explain(BubbleHint.text(forKeysOn: shownFocus, in: model.content))
    }

    /// - Returns: Whether the key means something here.
    func handle(_ event: NSEvent, in scene: BubbleScene) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        // The key for menus since macOS 15. Until then it arrives here.
        if modifiers == .control, [36, 76].contains(event.keyCode) {
            shownFocus.map(view.showMenu)
            return true
        }
        let direction = Self.arrowKeys[event.keyCode]
        if modifiers == .option, let direction, case .title(let id) = shownFocus {
            view.nudge(id, toward: direction)
            return true
        }
        guard modifiers.isEmpty else {
            return false
        }
        switch Int(event.keyCode) {
        case 123...126: direction.map { move(toward: $0, in: scene) }
        case 49: shownFocus.map(view.activate)
        case 36, 76: activateWithReturn()
        case 51, 117: takeOut()
        default: return false
        }
        explainFocus()
        return true
    }

    /// The first key only shows where the keyboard is.
    private func move(toward direction: SIMD2<Double>, in scene: BubbleScene) {
        if let shownFocus {
            focus = Self.next(from: shownFocus, toward: direction, in: scene) ?? focus
        } else if !isFocusThere {
            focus = model.content.bubbles.first.map { .title($0.id) }
        }
        showsFocus = true
    }

    /// The nearest element in a direction. What is more beside the way than ahead only counts if there is nothing else.
    /// Otherwise, some elements could never be reached.
    static func next(
        from focus: BubbleScene.Element, toward direction: SIMD2<Double>, in scene: BubbleScene
    ) -> BubbleScene.Element? {
        func place(_ element: BubbleScene.Element) -> SIMD2<Double>? {
            // An app and the button beside it are in one row, although only the app has a name below.
            let frame = if case .app(let id) = element { scene.iconFrame(of: .app(id), at: nil) } else { scene.frame(of: element, at: nil) }
            return frame.map { SIMD2($0.midX, $0.midY) }
        }
        guard let start = place(focus) else {
            return nil
        }
        let apps = scene.content.apps.map { BubbleScene.Element.app($0.id) }
        let bubbles = scene.content.bubbles.flatMap { [BubbleScene.Element.title($0.id), .addButton($0.id)] }
        let ways = (apps + bubbles).compactMap { element -> (element: BubbleScene.Element, cost: Double)? in
            guard element != focus, let way = place(element).map({ $0 - start }) else {
                return nil
            }
            let ahead = (way * direction).sum()
            let aside = (way - direction * ahead).length
            return ahead > 4 ? (element, way.length + 0.5 * aside + (aside > ahead ? 10_000 : 0)) : nil
        }
        // Of an app and a button that are equally close, the app comes first.
        return ways.min { $0.cost < $1.cost - 0.01 }?.element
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
