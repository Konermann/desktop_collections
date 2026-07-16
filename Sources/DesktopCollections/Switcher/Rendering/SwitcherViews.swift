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
    struct Connection {
        var source: NSView
        var destination: NSView
    }

    var connections: [Connection] = [] {
        didSet {
            needsDisplay = true
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        SwitcherIconView.everywhereOpenWindowColor.withAlphaComponent(0.72).setStroke()
        for connection in connections {
            guard connection.source.window === window,
                  connection.destination.window === window else {
                continue
            }

            let sourceRect = convert(connection.source.bounds, from: connection.source)
            let destinationRect = convert(connection.destination.bounds, from: connection.destination)
            let endpoints = closestVerticalEndpoints(sourceRect, destinationRect)
            let verticalDistance = endpoints.destination.y - endpoints.source.y
            let path = NSBezierPath()
            path.move(to: endpoints.source)
            path.curve(
                to: endpoints.destination,
                controlPoint1: NSPoint(
                    x: endpoints.source.x,
                    y: endpoints.source.y + verticalDistance * 0.42
                ),
                controlPoint2: NSPoint(
                    x: endpoints.destination.x,
                    y: endpoints.destination.y - verticalDistance * 0.42
                )
            )
            path.lineWidth = 2.5
            path.lineCapStyle = .round
            path.stroke()
        }
    }

    private func closestVerticalEndpoints(
        _ sourceRect: NSRect,
        _ destinationRect: NSRect
    ) -> (source: NSPoint, destination: NSPoint) {
        let sourceAboveDestination = abs(sourceRect.minY - destinationRect.maxY) <
            abs(sourceRect.maxY - destinationRect.minY)
        if sourceAboveDestination {
            return (
                NSPoint(x: sourceRect.midX, y: sourceRect.minY),
                NSPoint(x: destinationRect.midX, y: destinationRect.maxY)
            )
        }
        return (
            NSPoint(x: sourceRect.midX, y: sourceRect.maxY),
            NSPoint(x: destinationRect.midX, y: destinationRect.minY)
        )
    }
}

final class SwitcherIconFlowView: NSView {
    var itemSize = NSSize(width: 98, height: 108)
    var horizontalSpacing: CGFloat = 14
    var verticalSpacing: CGFloat = 8
    var preferredWidth: CGFloat = 98 {
        didSet {
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    override var isFlipped: Bool {
        true
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: preferredWidth, height: preferredHeight(for: preferredWidth))
    }

    func preferredHeight(for width: CGFloat) -> CGFloat {
        guard !subviews.isEmpty else {
            return itemSize.height
        }
        let columns = columnCount(for: width)
        let rows = Int(ceil(Double(subviews.count) / Double(columns)))
        return CGFloat(rows) * itemSize.height + CGFloat(max(rows - 1, 0)) * verticalSpacing
    }

    override func layout() {
        super.layout()

        let columns = columnCount(for: bounds.width)
        guard columns > 0 else {
            return
        }

        for (index, subview) in subviews.enumerated() {
            let row = index / columns
            let column = index % columns
            let itemsInRow = min(columns, subviews.count - row * columns)
            let rowWidth = CGFloat(itemsInRow) * itemSize.width + CGFloat(max(itemsInRow - 1, 0)) * horizontalSpacing
            let x = max(0, (bounds.width - rowWidth) / 2) + CGFloat(column) * (itemSize.width + horizontalSpacing)
            let y = CGFloat(row) * (itemSize.height + verticalSpacing)
            subview.frame = NSRect(origin: NSPoint(x: x, y: y), size: itemSize)
        }
    }

    private func columnCount(for width: CGFloat) -> Int {
        let availableWidth = max(width, itemSize.width)
        return max(1, Int((availableWidth + horizontalSpacing) / (itemSize.width + horizontalSpacing)))
    }
}

final class SwitcherIconView: NSView {
    static let everywhereOpenWindowColor = NSColor(
        calibratedRed: 0.08,
        green: 0.24,
        blue: 0.52,
        alpha: 1
    )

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
    var isUnexpectedlyPresent = false {
        didSet {
            needsDisplay = true
        }
    }
    var showsEverywhereOpenWindowAccent = false {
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
        if showsEverywhereOpenWindowAccent {
            Self.everywhereOpenWindowColor.withAlphaComponent(isSelected ? 0.24 : 0.16).setFill()
            roundedPath(for: highlightRect, radius: 12).fill()
            Self.everywhereOpenWindowColor.withAlphaComponent(0.82).setStroke()
            let strokePath = roundedPath(for: highlightRect, radius: 12)
            strokePath.lineWidth = 1
            strokePath.stroke()
        }

        if isSelected {
            NSColor.controlAccentColor.withAlphaComponent(isMisplaced ? 0.18 : 0.22).setFill()
            roundedPath(for: highlightRect, radius: 12).fill()
        }

        if isUnexpectedlyPresent {
            NSColor.systemGreen.withAlphaComponent(isSelected ? 0.16 : 0.10).setFill()
            roundedPath(for: highlightRect, radius: 12).fill()
            NSColor.systemGreen.withAlphaComponent(0.55).setStroke()
            let strokePath = roundedPath(for: highlightRect, radius: 12)
            strokePath.lineWidth = 1
            strokePath.stroke()
        }

        if isMisplaced {
            NSColor.systemRed.withAlphaComponent(isSelected ? 0.28 : 0.18).setFill()
            roundedPath(for: highlightRect, radius: 12).fill()
            NSColor.systemRed.withAlphaComponent(0.78).setStroke()
            let strokePath = roundedPath(for: highlightRect, radius: 12)
            strokePath.lineWidth = 1.5
            strokePath.stroke()
        }
    }

    private func roundedPath(for rect: NSRect, radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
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
