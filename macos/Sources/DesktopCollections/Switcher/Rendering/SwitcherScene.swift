import AppKit

/// Everything that the switcher shows while one row is selected: the rows, their titles and the lines between them.
///
/// Several scenes lie on top of each other. All of them are drawn, but only one is visible, so that a key press only
/// has to show another one.
final class SwitcherScene {
    let view = SwitcherSceneView()
    let connectionView = SwitcherConnectionView()
    let rowsCanvas = SwitcherRowsCanvasView()
    let titleOverlayView = SwitcherPassThroughOverlayView()
    /// The selected row.
    var rowID: UUID?
    /// Whether it still shows what a key press would lead to.
    var isReady = false
    private(set) var metrics: SwitcherLayoutMetrics?
    private(set) var tilesByRowIndex: [Int: [SwitcherIconView]] = [:]
    private var highlighted: (row: Int, item: Int)?
    private var rowPool: [SwitcherRowContainerView] = []
    private var titlePool: [SwitcherRowTitleView] = []
    private var activeRowCount = 0

    init() {
        titleOverlayView.wantsLayer = true
        titleOverlayView.layer?.zPosition = 10_000
        for part in [connectionView, rowsCanvas, titleOverlayView] {
            part.translatesAutoresizingMaskIntoConstraints = true
            view.addSubview(part)
        }
    }

    /// A hidden view would only be drawn once it appears. A transparent one is ready.
    var isVisible: Bool {
        get { view.alphaValue > 0 }
        set { view.alphaValue = newValue ? 1 : 0 }
    }

    /// Whether the apps react to the pointer. Changing it takes longer than showing the scene.
    var takesPointer = true {
        didSet {
            if takesPointer != oldValue {
                rowPool.forEach { $0.iconFlow.takesPointer = takesPointer }
            }
        }
    }

    var size: NSSize {
        view.frame.size
    }

    // MARK: Drawing

    func beginRenderPass() {
        tilesByRowIndex.removeAll(keepingCapacity: true)
        highlighted = nil
        activeRowCount = 0
    }

    func dequeueRowView(at slot: Int) -> SwitcherRowContainerView {
        while rowPool.count <= slot {
            let rowView = SwitcherRowContainerView()
            rowView.iconFlow.takesPointer = takesPointer
            rowView.isHidden = true
            rowsCanvas.addSubview(rowView)
            rowPool.append(rowView)
        }
        let rowView = rowPool[slot]
        if rowView.isHidden {
            rowView.isHidden = false
        }
        activeRowCount = max(activeRowCount, slot + 1)
        return rowView
    }

    func configureTitle(
        at slot: Int,
        _ content: SwitcherRowTitle,
        appearance: SwitcherRowAppearance,
        isCurrent: Bool,
        toolTip: String?,
        onClick: (() -> Void)?
    ) {
        while titlePool.count <= slot {
            titlePool.append(makeTitle())
        }
        let title = titlePool[slot], opacity = isCurrent ? 1 : appearance.dimmed
        if title.isHidden {
            title.isHidden = false
        }
        if title.alphaValue != opacity {
            title.alphaValue = opacity
        }
        title.content = .init(
            title: content, font: appearance.titleFont, pixelsPerPoint: view.window?.backingScaleFactor ?? 2
        )
        title.onClick = onClick
        // Beside the title of the current row, a click closes the switcher.
        title.takesClicksBeside = !isCurrent
        let toolTip = takesPointer ? toolTip : nil
        if title.toolTip != toolTip {
            title.toolTip = toolTip
        }
    }

    private func makeTitle() -> SwitcherRowTitleView {
        let title = SwitcherRowTitleView()
        title.layer?.zPosition = 10_001
        title.isHidden = true
        titleOverlayView.addSubview(title)
        return title
    }

    func setTiles(_ tiles: [SwitcherIconView], forRowAt index: Int) {
        tilesByRowIndex[index] = tiles
    }

    func endRenderPass(metrics: SwitcherLayoutMetrics, highlighting row: Int, item: Int) {
        self.metrics = metrics
        highlighted = (row, item)
        for rowView in rowPool.dropFirst(activeRowCount) where !rowView.isHidden {
            rowView.isHidden = true
        }
        for title in titlePool.dropFirst(activeRowCount) where !title.isHidden {
            title.isHidden = true
        }
        rowsCanvas.activeRows = Array(rowPool.prefix(activeRowCount))
        rowsCanvas.activeTitles = Array(titlePool.prefix(activeRowCount))
        rowsCanvas.spacing = metrics.spacing
        connectionView.lineWidth = metrics.spacing.line
        let frame = NSRect(x: 0, y: 0, width: metrics.panelWidth, height: metrics.panelHeight)
        if view.frame != frame {
            view.frame = frame
            for part in view.subviews {
                part.frame = view.bounds
            }
        }
        rowsCanvas.layoutRowsAndTitles()
    }

    // MARK: Memory

    /// Frees what earlier selections needed.
    func releaseHiddenViews() {
        for row in rowPool.dropFirst(activeRowCount) {
            row.removeFromSuperview()
        }
        for title in titlePool.dropFirst(activeRowCount) {
            title.removeFromSuperview()
        }
        rowPool.removeSubrange(min(activeRowCount, rowPool.count)...)
        titlePool.removeSubrange(min(activeRowCount, titlePool.count)...)
        rowPool.forEach { $0.iconFlow.releaseHiddenTiles() }
    }

    /// The icons, names and titles that it shows.
    var pictures: Set<ObjectIdentifier> {
        let tiles = rowPool.flatMap { $0.iconFlow.activeTiles() }.flatMap(\.pictures)
        return Set((tiles + titlePool.compactMap(\.picture)).map(ObjectIdentifier.init))
    }

    // MARK: Selection

    /// Marks another app of the selected row, without drawing anything else.
    ///
    /// - Returns: Whether the scene shows that row with as many apps.
    func highlight(row: Int, item: Int, of count: Int) -> Bool {
        guard let highlighted, highlighted.row == row,
              let tiles = tilesByRowIndex[row], tiles.count == count, tiles.indices.contains(item) else {
            return false
        }
        if highlighted.item != item, tiles.indices.contains(highlighted.item) {
            tiles[highlighted.item].isSelected = false
        }
        tiles[item].isSelected = true
        self.highlighted = (row, item)
        return true
    }
}

final class SwitcherSceneView: NSView {
    override var isFlipped: Bool {
        true
    }

    /// Nobody should hear about what is not visible.
    override func accessibilityChildren() -> [Any]? {
        alphaValue > 0 ? super.accessibilityChildren() : []
    }
}
