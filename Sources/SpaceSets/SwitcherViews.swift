import AppKit

final class SwitcherPanel: NSPanel {
    var onScroll: ((NSEvent) -> Void)?

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        true
    }

    override func scrollWheel(with event: NSEvent) {
        onScroll?(event)
    }
}

final class SwitcherOverlayView: NSView {
    weak var switcherContentView: NSView?
    var onCancel: (() -> Void)?
    var onScroll: ((NSEvent) -> Void)?
    var onMouseMoved: ((NSEvent) -> Void)?

    override var acceptsFirstResponder: Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else {
            return nil
        }

        if let iconView = switcherIconView(at: point) {
            return iconView
        }

        return self
    }

    override func mouseDown(with event: NSEvent) {
        onCancel?()
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel?()
    }

    override func otherMouseDown(with event: NSEvent) {
        onCancel?()
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseMoved?(event)
    }

    override func mouseDragged(with event: NSEvent) {
        onMouseMoved?(event)
    }

    override func scrollWheel(with event: NSEvent) {
        onScroll?(event)
    }

    private func switcherIconView(at point: NSPoint) -> SwitcherIconView? {
        guard let switcherContentView else {
            return nil
        }

        let contentPoint = convert(point, to: switcherContentView)
        guard switcherContentView.bounds.contains(contentPoint) else {
            return nil
        }

        return switcherIconView(in: switcherContentView, at: contentPoint)
    }

    private func switcherIconView(in view: NSView, at point: NSPoint) -> SwitcherIconView? {
        for subview in view.subviews.reversed() {
            guard !subview.isHidden,
                  subview.alphaValue > 0 else {
                continue
            }

            let subviewPoint = view.convert(point, to: subview)
            guard subview.bounds.contains(subviewPoint) else {
                continue
            }

            if let iconView = subview as? SwitcherIconView {
                return iconView
            }

            if let iconView = switcherIconView(in: subview, at: subviewPoint) {
                return iconView
            }
        }

        return nil
    }
}

final class SwitcherLabelField: NSTextField {
    convenience init(labelWithString string: String) {
        self.init(frame: .zero)
        stringValue = string
        isBordered = false
        isEditable = false
        isSelectable = false
        drawsBackground = false
        backgroundColor = .clear
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

final class SwitcherPassThroughOverlayView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

final class SwitcherIconView: NSView {
    var isSelected = false {
        didSet {
            needsDisplay = true
        }
    }
    var isMisplaced = false {
        didSet {
            needsDisplay = true
        }
    }
    var onClick: (() -> Void)?
    var onHover: (() -> Void)?
    var onMouseMoved: ((NSEvent) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for trackingArea in trackingAreas {
            removeTrackingArea(trackingArea)
        }

        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let highlightRect = bounds.insetBy(dx: 3, dy: 3)
        if isSelected {
            NSColor.controlAccentColor.withAlphaComponent(isMisplaced ? 0.18 : 0.22).setFill()
            highlightRect.roundedPath(radius: 12).fill()
        }

        if isMisplaced {
            NSColor.systemRed.withAlphaComponent(isSelected ? 0.28 : 0.18).setFill()
            highlightRect.roundedPath(radius: 12).fill()
            NSColor.systemRed.withAlphaComponent(0.78).setStroke()
            let strokePath = highlightRect.roundedPath(radius: 12)
            strokePath.lineWidth = 1.5
            strokePath.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?()
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseMoved?(event)
    }

    override func mouseDragged(with event: NSEvent) {
        onMouseMoved?(event)
    }
}

extension NSRect {
    func roundedPath(radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: self, xRadius: radius, yRadius: radius)
    }
}
