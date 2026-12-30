import AppKit

/// The collections as soft bubbles that share their apps, always slightly in motion.
final class BubblesView: NSView, NSViewToolTipOwner {
    private let model: CollectionsPageModel
    private var scene = BubbleScene()
    private let canvas = BubbleCanvas()
    private var looks = BubbleLooks()
    private let bar: BubbleBar
    private lazy var clock = FrameClock(view: self) { [weak self] in self?.drawNextFrame(after: $0) }
    private lazy var pointer = BubblePointer(view: self, model: model)
    private lazy var popovers = BubblePopovers(view: self, model: model)
    private lazy var keyboard = BubbleKeyboard(view: self, model: model)
    private var shownContent: BubbleContent?
    private var shownPlaces = ChosenPlaces()
    private var shownScale: BubbleLayout.Scale?
    private var shownStyle: BubbleStyle?
    /// An app that somebody drags here from the Finder.
    private var visitor: SettingsApp?
    /// Nobody else keeps them, but macOS asks the same ones again later.
    private var accessibilityElements: [Any]?

    init(model: CollectionsPageModel) {
        self.model = model
        bar = BubbleBar(model: model)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(canvas.layer)
        addSubview(bar.newButton)
        addSubview(bar.hiddenButton)
        registerForDraggedTypes([.fileURL])
        setAccessibilityRole(.group)
        setAccessibilityLabel("Collections and their apps")
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        ))
        observeVisibility()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool {
        true
    }

    // MARK: Changes

    /// Takes over what has changed in the model.
    func update() {
        bar.update()
        arrange()
        popovers.update()
        redraw()
    }

    private func arrange() {
        let area = bounds.insetBy(dx: 10, dy: 0)
        // Nothing may move away from the pointer that holds it.
        guard area.width > 0, area.height > 0, !pointer.isDragging else {
            return
        }
        bar.layout(in: bounds)
        let content = model.content
        if content != shownContent || area != scene.area || model.places != shownPlaces {
            let newID = content.bubbles.last { $0.id.collectionID != nil && shownContent?[$0.id] == nil }?.id
            scene.show(
                content,
                titles: Dictionary(uniqueKeysWithValues: content.bubbles.map { ($0.id, BubbleStyle.title(of: $0)) }),
                in: area,
                // Whole points, because half a point more or less is no reason to arrange everything anew.
                beside: [bar.newButton.frame.integral, bar.hiddenButton.frame.integral],
                places: model.places,
                at: isAnimated && shownContent != nil ? now : nil
            ) { [bar] part in
                bar.origin(of: part, newCollection: newID)
            }
            shownContent = content
            shownPlaces = model.places
            shownStyle = nil
            accessibilityElements = nil
            didArrange()
        }
        if shownStyle == nil || shownScale != scene.layout.scale {
            let style = BubbleStyle(for: self)
            shownStyle = style
            shownScale = scene.layout.scale
            canvas.update(content, scene.layout.scale, size: bounds.size, style)
        }
    }

    private func didArrange() {
        updateToolTips()
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    override func layout() {
        super.layout()
        arrange()
        popovers.follow()
        redraw()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        shownStyle = nil
        needsLayout = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        shownStyle = nil
        needsLayout = true
    }

    /// Names can be too long for their place, and small icons have none.
    private func updateToolTips() {
        removeAllToolTips()
        for app in shownContent?.apps ?? [] {
            if let frame = scene.frame(of: .app(app.id), at: nil) {
                addToolTip(frame, owner: self, userData: nil)
            }
        }
    }

    /// AppKit does not keep the owner of a tooltip, so that nothing but the view itself can answer.
    func view(
        _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?
    ) -> String {
        guard case .app(let id) = element(at: point) else {
            return ""
        }
        return model.content.app(id)?.app.name ?? ""
    }

    // MARK: Frames

    private var now: Double {
        CACurrentMediaTime()
    }

    /// Without anybody who looks, everything is at its place at once.
    private var isAnimated: Bool {
        window?.occlusionState.contains(.visible) == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var wobbles: Bool {
        isAnimated && NSApp.isActive
    }

    /// Without somebody who looks, nothing moves and nothing has to be drawn.
    private func observeVisibility() {
        let changed = #selector(visibilityDidChange)
        for name in [
            NSWindow.didChangeOcclusionStateNotification,
            NSApplication.didBecomeActiveNotification,
            NSApplication.didResignActiveNotification
        ] {
            NotificationCenter.default.addObserver(self, selector: changed, name: name, object: nil)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: changed, name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
    }

    @objc private func visibilityDidChange() {
        redraw()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            pointer.stop()
            popovers.close()
            clock.stop()
        }
    }

    private func redraw() {
        updateLooks()
        if isAnimated {
            // Whatever has happened, the first picture of it should not be late.
            clock.isFast = true
            clock.start()
        } else {
            clock.stop()
            draw(at: now, after: nil)
        }
    }

    private func drawNextFrame(after seconds: Double) {
        guard isAnimated else {
            redraw()
            return
        }
        let now = now
        looks.wobble += wobbles ? seconds * Motion.haste(of: .wave) : 0
        guard clock.isFast else {
            // Everything has settled, and whatever happens next asks for a fast frame.
            canvas.draw(scene, at: now, looks, onlyOutlines: true)
            if !wobbles {
                clock.stop()
            }
            return
        }
        scene.advance(to: now, by: seconds, pointer: pointer.position)
        draw(at: now, after: seconds)
        let isMoving = scene.isMoving(at: now)
        if isMoving {
            popovers.follow()
            if pointer.lookAgain() {
                updateLooks()
            }
        }
        clock.isFast = isMoving || looks.isMoving || pointer.isDragging
        if !clock.isFast, !wobbles {
            clock.stop()
        }
    }

    /// - Parameter seconds: How long the last picture was there. Without them, all looks are there at once.
    private func draw(at time: Double, after seconds: Double?) {
        looks.light.follow(scene.lights(from: pointer.position, at: time))
        looks.step(by: seconds)
        canvas.draw(scene, at: time, looks)
    }

    private func updateLooks() {
        let receivers = pointer.receivers
        looks.pointedAt = pointer.pointedAt
        looks.focused = keyboard.shownFocus
        looks.renamed = model.renamedID.map(BubbleID.collection)
        looks.draggedAppID = pointer.draggedApp?.id
        looks.dragLabel = pointer.drop?.label(in: model.content)
        looks.swelling.goals = pointer.draggedApp == nil ? [:] : Dictionary(uniqueKeysWithValues: receivers.map { ($0, 7) })
        looks.emphasis.goals = model.selectedID.map { [$0: 0.65] } ?? [:]
        switch pointer.pointedAt {
        case .bubble(let id), .title(let id), .menu(let id), .addButton(let id): looks.emphasis.goals[id, default: 0] += 0.25
        case .app, nil: break
        }
        for id in receivers.union(pointer.draggedBubble.map { [$0] } ?? []) {
            looks.emphasis.goals[id] = 1
        }
        let grown = pointer.draggedApp?.id ?? model.openAppID ?? {
            if case .app(let id) = pointer.pointedAt { id } else { nil }
        }()
        looks.growth.goals = grown.map { [$0: pointer.isDragging ? 0.10 : 0.05] } ?? [:]
        looks.isAttracted = pointer.position != nil && !pointer.isDragging
        pointer.position.map { looks.point(at: $0) }
        bar.highlight(pointer.draggedApp == nil ? nil : pointer.target)
    }

    // MARK: Places

    func element(at point: CGPoint) -> BubbleScene.Element? {
        scene.element(at: point, time: now)
    }

    func frame(of element: BubbleScene.Element) -> CGRect? {
        scene.frame(of: element, at: now)
    }

    func iconFrame(of part: BubblePart) -> CGRect? {
        scene.iconFrame(of: part, at: now)
    }

    func bubbles(at point: CGPoint) -> Set<BubbleID> {
        scene.bubbles(at: point, time: now)
    }

    func target(at point: CGPoint) -> BubbleTarget {
        bar.target(at: point) ?? .bubbles(bubbles(at: point))
    }

    // MARK: Dragging

    func carry(_ element: BubbleScene.Element, by way: CGSize) {
        scene.carry(element, by: way, at: isAnimated ? now : nil)
    }

    /// A bubble stays where somebody lets go of it. An app is not in here, because it belongs into a bubble.
    func dropBubble() {
        didMoveBubbles(to: scene.drop(at: isAnimated ? now : nil))
    }

    /// Moves a bubble without a pointer.
    /// - Returns: Whether it could go there.
    @discardableResult
    func nudge(_ id: BubbleID, toward direction: SIMD2<Double>) -> Bool {
        guard let places = scene.nudge(id, toward: direction, at: isAnimated ? now : nil) else {
            return false
        }
        didMoveBubbles(to: places)
        redraw()
        return true
    }

    private func didMoveBubbles(to places: ChosenPlaces) {
        model.arrange(places)
        // They are there already.
        shownPlaces = model.places
        didArrange()
    }

    /// Whatever still follows the pointer goes to its new place, or back.
    func endCarrying() {
        arrange()
        scene.putBack(at: isAnimated ? now : nil)
        redraw()
    }

    // MARK: Acting

    /// A click, or the key that stands for it.
    func activate(_ element: BubbleScene.Element?) {
        switch element {
        case .app(let id):
            model.addingID = nil
            model.openAppID = popovers.hasJustClosed(.app(id), with: pointerDown) ? nil : id
        case .addButton(let id):
            model.openAppID = nil
            model.addingID = popovers.hasJustClosed(.addButton(id), with: pointerDown) ? nil : id
        case .title(let id), .menu(let id), .bubble(let id):
            model.select(id)
        case nil:
            model.select(nil)
        }
    }

    func showMenu(of element: BubbleScene.Element) {
        guard let menu = BubbleMenu.menu(for: element, model), let frame = frame(of: element) else {
            return
        }
        menu.popUp(positioning: nil, at: NSPoint(x: frame.minX, y: frame.maxY + 4), in: self)
        pointer.leave()
        redraw()
    }

    /// The key for menus, usually Control-Return.
    @available(macOS 15.0, *)
    override func showContextMenuForSelection(_ sender: Any?) {
        keyboard.shownFocus.map(showMenu)
    }

    // MARK: Mouse

    private var pointerDown: NSEvent?

    private func point(of event: NSEvent) -> CGPoint {
        convert(event.locationInWindow, from: nil)
    }

    override func mouseMoved(with event: NSEvent) {
        pointer.move(to: point(of: event))
        redraw()
    }

    override func mouseEntered(with event: NSEvent) {
        mouseMoved(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        pointer.leave()
        redraw()
    }

    override func mouseDown(with event: NSEvent) {
        pointerDown = event
        window?.makeFirstResponder(self)
        keyboard.hideFocus()
        pointer.press(at: point(of: event), clickCount: event.clickCount)
        redraw()
    }

    override func mouseDragged(with event: NSEvent) {
        pointer.drag(to: point(of: event), modifiers: event.modifierFlags)
        redraw()
    }

    override func mouseUp(with event: NSEvent) {
        pointer.release(at: point(of: event), modifiers: event.modifierFlags)
        // The next key has nothing to do with this click.
        pointerDown = nil
        redraw()
    }

    override func flagsChanged(with event: NSEvent) {
        if pointer.isDragging, let position = pointer.position {
            pointer.update(at: position, modifiers: event.modifierFlags)
            redraw()
        }
        super.flagsChanged(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        BubbleMenu.menu(for: element(at: point(of: event)), model)
    }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool {
        true
    }

    override func becomeFirstResponder() -> Bool {
        keyboard.didArrive(with: NSApp.currentEvent)
        redraw()
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        keyboard.hideFocus()
        redraw()
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        if pointer.isDragging {
            // Nothing else than Escape has a meaning now.
            if event.keyCode == 53 {
                pointer.cancel()
            }
        } else if !keyboard.handle(event, in: scene) {
            super.keyDown(with: event)
        }
        redraw()
    }

    // MARK: Apps from the Finder

    private func application(in info: NSDraggingInfo) -> URL? {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (urls as? [URL])?.first { $0.pathExtension == "app" }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        visitor = application(in: sender).flatMap(model.appSettings.app)
        return draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let visitor else {
            return []
        }
        pointer.visit(with: visitor, at: convert(sender.draggingLocation, from: nil))
        redraw()
        return pointer.target == .bubbles([]) ? [] : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        endVisit()
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let isApp = visitor != nil
        endVisit(droppingAt: convert(sender.draggingLocation, from: nil))
        return isApp
    }

    private func endVisit(droppingAt point: CGPoint? = nil) {
        if visitor != nil {
            visitor = nil
            pointer.endVisit(droppingAt: point)
            redraw()
        }
    }

    // MARK: VoiceOver

    override func accessibilityChildren() -> [Any]? {
        let bubbles = accessibilityElements ?? BubbleAccessibility.elements(for: shownContent ?? model.content, in: self)
        accessibilityElements = bubbles
        // The buttons, and the text field for a name while there is one.
        return bubbles + NSAccessibility.unignoredChildren(from: subviews)
    }
}
