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
    /// The small switcher in the settings takes no keys.
    var isPreview = false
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
        !isPreview
    }

    override func layout() {
        super.layout()
        guard let switcherContentView else {
            return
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
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else {
            return nil
        }

        if let iconView = switcherIconView(at: point) {
            return iconView
        }

        if let title = clickableTitle(at: point) {
            return title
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

    private func clickableTitle(at point: NSPoint) -> SwitcherRowTitleView? {
        guard let switcherContentView else {
            return nil
        }

        let contentPoint = convert(point, to: switcherContentView)
        guard switcherContentView.bounds.contains(contentPoint) else {
            return nil
        }

        return clickableTitle(in: switcherContentView, at: contentPoint)
    }

    private func clickableTitle(in view: NSView, at point: NSPoint) -> SwitcherRowTitleView? {
        for subview in view.subviews.reversed() {
            guard !subview.isHidden,
                  subview.alphaValue > 0 else {
                continue
            }

            let subviewPoint = view.convert(point, to: subview)
            guard subview.bounds.contains(subviewPoint) else {
                continue
            }

            if let title = subview as? SwitcherRowTitleView, title.takesClick(at: subviewPoint) {
                return title
            }

            if let title = clickableTitle(in: subview, at: subviewPoint) {
                return title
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

    var lineWidth: CGFloat {
        get { lineLayer.lineWidth }
        set {
            if newValue != lineLayer.lineWidth {
                lineLayer.lineWidth = newValue
            }
        }
    }

    /// Drawing into a bitmap as large as the panel would take longer than everything else in it.
    private let lineLayer = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        lineLayer.fillColor = nil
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
    var grid = SwitcherTileGrid(itemSize: .zero, horizontalSpacing: 0, verticalSpacing: 0)
    /// Whether the apps react to the pointer.
    var takesPointer = true {
        didSet {
            iconPool.forEach { $0.takesPointer = takesPointer }
        }
    }
    private var iconPool: [SwitcherIconView] = []
    private var activeTileCount = 0
    private let emptyLabel = NSTextField(labelWithString: "")

    override var isFlipped: Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = true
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
            tile.takesPointer = takesPointer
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

    func finishTilePass(activeCount: Int, emptyMessage: String?, messageFontSize: CGFloat, alpha: CGFloat) {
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
            if emptyLabel.font?.pointSize != messageFontSize {
                emptyLabel.font = .systemFont(ofSize: messageFontSize)
            }
            if emptyLabel.alphaValue != alpha {
                emptyLabel.alphaValue = alpha
            }
            if emptyLabel.isHidden {
                emptyLabel.isHidden = false
            }
        } else if !emptyLabel.isHidden {
            emptyLabel.isHidden = true
        }
    }

    func releaseHiddenTiles() {
        for tile in iconPool.dropFirst(activeTileCount) {
            tile.removeFromSuperview()
        }
        iconPool.removeSubrange(min(activeTileCount, iconPool.count)...)
    }

    func activeTiles() -> [SwitcherIconView] {
        Array(iconPool.prefix(activeTileCount))
    }

    override func layout() {
        super.layout()
        layoutTiles()
    }

    func layoutTiles() {
        let width = bounds.width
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

        let columns = grid.columns(in: width)
        let stepX = grid.itemSize.width + grid.horizontalSpacing
        let stepY = grid.itemSize.height + grid.verticalSpacing
        for index in 0..<activeTileCount {
            let tile = iconPool[index]
            let row = index / columns
            let column = index % columns
            let rowWidth = grid.width(columns: min(columns, activeTileCount - row * columns))
            let x = max(0, floor((width - rowWidth) / 2)) + CGFloat(column) * stepX
            let y = CGFloat(row) * stepY
            let targetFrame = NSRect(origin: NSPoint(x: x, y: y), size: grid.itemSize)
            if tile.frame != targetFrame {
                tile.frame = targetFrame
            }
            tile.applyLayoutIfNeeded()
        }
    }
}
