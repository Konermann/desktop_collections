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
    /// Shows everything smaller if it does not fit, for the preview in the settings.
    var shrinksToFit = false
    var panelSize = NSSize(width: 560, height: 124) {
        didSet {
            if panelSize != oldValue {
                needsLayout = true
            }
        }
    }
    var onCancel: (() -> Void)?
    var onScroll: ((NSEvent) -> Void)?
    var onMouseMoved: ((NSEvent) -> Void)?

    override var acceptsFirstResponder: Bool {
        true
    }

    override func layout() {
        super.layout()
        guard let switcherContentView else {
            return
        }
        if shrinksToFit {
            let scale = min(frame.width / panelSize.width, frame.height / panelSize.height, 1)
            let size = NSSize(width: frame.width / scale, height: frame.height / scale)
            if scale > 0, bounds.size != size {
                setBoundsSize(size)
            }
        }
        let targetFrame = NSRect(
            x: floor((bounds.width - panelSize.width) / 2),
            y: floor((bounds.height - panelSize.height) / 2),
            width: panelSize.width,
            height: panelSize.height
        )
        if switcherContentView.frame != targetFrame {
            switcherContentView.frame = targetFrame
        }
        for subview in switcherContentView.subviews {
            if subview.frame != switcherContentView.bounds {
                subview.frame = switcherContentView.bounds
            }
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else {
            return nil
        }

        if let iconView = switcherIconView(at: point) {
            return iconView
        }

        if let clickableLabel = switcherClickableLabel(at: point) {
            return clickableLabel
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

    private func switcherClickableLabel(at point: NSPoint) -> SwitcherLabelField? {
        guard let switcherContentView else {
            return nil
        }

        let contentPoint = convert(point, to: switcherContentView)
        guard switcherContentView.bounds.contains(contentPoint) else {
            return nil
        }

        return switcherClickableLabel(in: switcherContentView, at: contentPoint)
    }

    private func switcherClickableLabel(in view: NSView, at point: NSPoint) -> SwitcherLabelField? {
        for subview in view.subviews.reversed() {
            guard !subview.isHidden,
                  subview.alphaValue > 0 else {
                continue
            }

            let subviewPoint = view.convert(point, to: subview)
            guard subview.bounds.contains(subviewPoint) else {
                continue
            }

            if let label = subview as? SwitcherLabelField, label.onClick != nil {
                return label
            }

            if let label = switcherClickableLabel(in: subview, at: subviewPoint) {
                return label
            }
        }

        return nil
    }
}

/// Evens out whatever shines through the panel, so labels stay readable over bright windows.
final class SwitcherBackdropTintView: NSView {
    static let tintColor = NSColor(name: "switcherBackdropTint") { appearance in
        appearance.isDark ?
            NSColor(white: 0.08, alpha: 0.5) :
            NSColor(white: 1, alpha: 0.5)
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {
        layer?.backgroundColor = Self.tintColor.cgColor
    }
}

final class SwitcherLabelField: NSTextField {
    var onClick: (() -> Void)?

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
        guard !isHidden, onClick != nil, bounds.contains(point) else {
            return nil
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        if let onClick {
            onClick()
        } else {
            super.mouseDown(with: event)
        }
    }
}

/// Holds the row titles above everything else without taking clicks from the tiles.
final class SwitcherPassThroughOverlayView: NSView {
    override var isFlipped: Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

/// Lines between a Quick Access app and its window in the selected collection. The view sits below
/// the rows, so a line never covers an icon or a label.
final class SwitcherConnectionView: NSView {
    struct Connection {
        var source: NSView
        var destination: NSView
    }

    var connections: [Connection] = [] {
        didSet {
            if !(connections.isEmpty && oldValue.isEmpty) {
                needsDisplay = true
            }
        }
    }

    /// Drawing into a bitmap as large as the panel would take longer than everything else in it.
    private let lineLayer = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        lineLayer.fillColor = nil
        lineLayer.lineWidth = 2.5
        lineLayer.lineCap = .round
        layer?.addSublayer(lineLayer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override var isFlipped: Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        if !connections.isEmpty {
            needsDisplay = true
        }
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override func updateLayer() {
        let path = CGMutablePath()
        for connection in connections {
            guard connection.source.window === window,
                  connection.destination.window === window else {
                continue
            }

            let sourceRect = convert(connection.source.bounds, from: connection.source)
            let destinationRect = convert(connection.destination.bounds, from: connection.destination)
            let endpoints = closestVerticalEndpoints(sourceRect, destinationRect)
            let verticalDistance = endpoints.destination.y - endpoints.source.y
            path.move(to: endpoints.source)
            path.addCurve(
                to: endpoints.destination,
                control1: NSPoint(
                    x: endpoints.source.x,
                    y: endpoints.source.y + verticalDistance * 0.42
                ),
                control2: NSPoint(
                    x: endpoints.destination.x,
                    y: endpoints.destination.y - verticalDistance * 0.42
                )
            )
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lineLayer.frame = bounds
        lineLayer.path = path
        lineLayer.strokeColor = SwitcherIconView.everywhereOpenWindowColor.withAlphaComponent(0.6).cgColor
        CATransaction.commit()
    }

    private func closestVerticalEndpoints(
        _ sourceRect: NSRect,
        _ destinationRect: NSRect
    ) -> (source: NSPoint, destination: NSPoint) {
        let sourceAboveDestination = abs(sourceRect.maxY - destinationRect.minY) <
            abs(sourceRect.minY - destinationRect.maxY)
        if sourceAboveDestination {
            return (
                NSPoint(x: sourceRect.midX, y: sourceRect.maxY),
                NSPoint(x: destinationRect.midX, y: destinationRect.minY)
            )
        }
        return (
            NSPoint(x: sourceRect.midX, y: sourceRect.minY),
            NSPoint(x: destinationRect.midX, y: destinationRect.maxY)
        )
    }
}

final class SwitcherIconFlowView: NSView {
    var itemSize = NSSize(width: 98, height: 108)
    var horizontalSpacing: CGFloat = 14
    var verticalSpacing: CGFloat = 8
    var preferredWidth: CGFloat = 98
    private var iconPool: [SwitcherIconView] = []
    private var activeTileCount = 0
    private let emptyLabel = NSTextField(labelWithString: "")

    override var isFlipped: Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = true
        emptyLabel.font = .systemFont(ofSize: 11)
        emptyLabel.textColor = .tertiaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = true
        emptyLabel.isHidden = true
        addSubview(emptyLabel)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    func dequeueTile(at index: Int) -> SwitcherIconView {
        while iconPool.count <= index {
            let tile = SwitcherIconView()
            tile.isHidden = true
            addSubview(tile)
            iconPool.append(tile)
        }
        let tile = iconPool[index]
        if tile.isHidden {
            tile.isHidden = false
        }
        return tile
    }

    func finishTilePass(activeCount: Int, emptyMessage: String?, isCurrentRow: Bool) {
        activeTileCount = activeCount
        if activeCount < iconPool.count {
            for idx in activeCount..<iconPool.count {
                if !iconPool[idx].isHidden {
                    iconPool[idx].isHidden = true
                }
            }
        }
        if activeCount == 0, let emptyMessage {
            if emptyLabel.stringValue != emptyMessage {
                emptyLabel.stringValue = emptyMessage
            }
            let targetAlpha: CGFloat = isCurrentRow ? 1 : 0.36
            if emptyLabel.alphaValue != targetAlpha {
                emptyLabel.alphaValue = targetAlpha
            }
            if emptyLabel.isHidden {
                emptyLabel.isHidden = false
            }
        } else if !emptyLabel.isHidden {
            emptyLabel.isHidden = true
        }
        layoutTiles()
    }

    func activeTiles() -> [SwitcherIconView] {
        Array(iconPool.prefix(activeTileCount))
    }

    override func layout() {
        super.layout()
        layoutTiles()
    }

    func layoutTiles() {
        let width = bounds.width > 0 ? bounds.width : preferredWidth
        if activeTileCount == 0 {
            if !emptyLabel.isHidden {
                let targetFrame = NSRect(
                    x: floor((width - 180) / 2),
                    y: floor((bounds.height - 24) / 2),
                    width: 180,
                    height: 24
                )
                if emptyLabel.frame != targetFrame {
                    emptyLabel.frame = targetFrame
                }
            }
            return
        }

        let columns = columnCount(for: width)
        guard columns > 0 else {
            return
        }

        let stepX = itemSize.width + horizontalSpacing
        let stepY = itemSize.height + verticalSpacing
        for index in 0..<activeTileCount {
            let tile = iconPool[index]
            let row = index / columns
            let column = index % columns
            let itemsInRow = min(columns, activeTileCount - row * columns)
            let rowWidth = CGFloat(itemsInRow) * itemSize.width +
                CGFloat(max(itemsInRow - 1, 0)) * horizontalSpacing
            let x = max(0, (width - rowWidth) / 2) + CGFloat(column) * stepX
            let y = CGFloat(row) * stepY
            let targetFrame = NSRect(origin: NSPoint(x: x, y: y), size: itemSize)
            if tile.frame != targetFrame {
                tile.frame = targetFrame
            }
            tile.applyLayoutIfNeeded()
        }
    }

    private func columnCount(for width: CGFloat) -> Int {
        let availableWidth = max(width, itemSize.width)
        return max(1, Int((availableWidth + horizontalSpacing) / (itemSize.width + horizontalSpacing)))
    }
}
