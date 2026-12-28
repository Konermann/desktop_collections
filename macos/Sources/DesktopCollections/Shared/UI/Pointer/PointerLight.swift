import SwiftUI

/// A light that follows the pointer. It falls softly on an area, and its edge shines where the pointer comes close.
///
/// Every box of a window has one, so it looks like a single light above all of them. Only a layer moves for it. That is so
/// cheap that it can happen with every picture of the display.
struct PointerLight<Outline: Shape>: NSViewRepresentable {
    let outline: Outline
    var color = NSColor.controlAccentColor

    init(_ outline: Outline, color: NSColor = .controlAccentColor) {
        self.outline = outline
        self.color = color
    }

    func makeNSView(context: Context) -> LightView {
        LightView()
    }

    func updateNSView(_ view: LightView, context: Context) {
        view.color = color
        view.outline = { outline.path(in: $0).cgPath }
    }
}

extension View {
    /// Lights up the edge and the area of a view that has this shape.
    func pointerLight(_ outline: some Shape, color: NSColor = .controlAccentColor) -> some View {
        overlay(PointerLight(outline, color: color).allowsHitTesting(false).accessibilityHidden(true))
    }
}

final class LightView: NSView {
    private static let radius: CGFloat = 170
    /// How far the light has faded on its way to the radius. It looks softer than a straight line.
    private static let fading: [(place: Double, strength: Double)] = [(0, 1), (0.2, 0.8), (0.45, 0.38), (0.7, 0.1), (1, 0)]

    var color = NSColor.controlAccentColor {
        didSet {
            if color != oldValue {
                updateColors()
            }
        }
    }

    var outline: (CGRect) -> CGPath = { CGPath(rect: $0, transform: nil) } {
        didSet { needsLayout = true }
    }

    private let light = CAGradientLayer()
    private let mask = CAShapeLayer()
    private weak var field: PointerField?
    private var scrolling: NSObjectProtocol?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        light.type = .radial
        light.startPoint = CGPoint(x: 0.5, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 1)
        light.bounds.size = CGSize(width: 2 * Self.radius, height: 2 * Self.radius)
        light.locations = Self.fading.map { NSNumber(value: $0.place) }
        light.opacity = 0
        mask.lineWidth = 1
        mask.strokeColor = .black
        layer?.mask = mask
        layer?.addSublayer(light)
        updateColors()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        scrolling.map(NotificationCenter.default.removeObserver)
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = bounds
        // The line is one point wide and lies inside of the edge.
        mask.path = outline(bounds.insetBy(dx: 0.5, dy: 0.5))
        CATransaction.commit()
        follow()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let color = color.usingColorSpace(.sRGB) ?? color
            light.colors = Self.fading.map { color.withAlphaComponent(0.9 * $0.strength).cgColor }
        }
        mask.fillColor = CGColor(gray: 0, alpha: effectiveAppearance.isDark ? 0.17 : 0.12)
    }

    // MARK: Pointer

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        field?.lights.remove(self)
        field = window.map(PointerField.of)
        field?.lights.add(self)
        scrolling.map(NotificationCenter.default.removeObserver)
        // The pointer can stay where it is while the page moves below it.
        scrolling = enclosingScrollView.map { scrollView in
            scrollView.contentView.postsBoundsChangedNotifications = true
            return NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: nil
            ) { [weak self] _ in self?.follow(isScrolling: true) }
        }
        follow()
    }

    /// Goes where the pointer is, a bit behind it.
    func follow(isScrolling: Bool = false) {
        guard let place = field?.place else {
            return fade(to: 0)
        }
        let goal = convert(place, from: nil)
        let isNear = bounds.insetBy(dx: -Self.radius, dy: -Self.radius).contains(goal)
        CATransaction.begin()
        // A light that was off starts at the pointer and does not come from somewhere else.
        CATransaction.setDisableActions(isScrolling || light.opacity == 0)
        CATransaction.setAnimationDuration(0.12)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        if isNear {
            light.position = goal
        }
        CATransaction.commit()
        fade(to: isNear ? 1 : 0)
    }

    private func fade(to opacity: Float) {
        guard light.opacity != opacity else {
            return
        }
        CATransaction.begin()
        CATransaction.setAnimationDuration(opacity == 0 ? 0.4 : 0.2)
        light.opacity = opacity
        CATransaction.commit()
    }

    /// Shines brighter for a moment, because somebody clicked.
    func flash() {
        guard light.opacity > 0 else {
            return
        }
        let flash = CAKeyframeAnimation(keyPath: "transform.scale")
        flash.values = [1, 1.35, 1]
        flash.keyTimes = [0, 0.25, 1]
        flash.duration = 0.5
        flash.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        light.add(flash, forKey: "flash")
    }
}

/// Knows where the pointer is in a window, for all lights in it.
final class PointerField: NSResponder {
    private static let fields = NSMapTable<NSWindow, PointerField>.weakToStrongObjects()

    let lights = NSHashTable<LightView>.weakObjects()
    /// In the window. Nothing if the pointer is somewhere else.
    private(set) var place: CGPoint?
    private var monitor: Any?

    static func of(_ window: NSWindow) -> PointerField {
        if let field = fields.object(forKey: window) {
            return field
        }
        let field = PointerField(window)
        fields.setObject(field, forKey: window)
        return field
    }

    private init(_ window: NSWindow) {
        super.init()
        window.contentView?.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self
        ))
        // Moves with a button pressed only go to the view below the pointer.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseDown]) { [weak self, weak window] event in
            if let self, let window, event.window === window {
                move(to: event.locationInWindow)
                if event.type == .leftMouseDown {
                    lights.allObjects.forEach { $0.flash() }
                }
            }
            return event
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        monitor.map(NSEvent.removeMonitor)
    }

    func move(to place: CGPoint?) {
        guard place != self.place else {
            return
        }
        self.place = place
        lights.allObjects.forEach { $0.follow() }
    }

    override func mouseEntered(with event: NSEvent) {
        move(to: event.locationInWindow)
    }

    override func mouseMoved(with event: NSEvent) {
        move(to: event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        move(to: nil)
    }
}
