import AppKit
import Foundation

/// Owns the views that show the rows, and uses them again for the next picture. The switcher has one with a
/// panel around it, and its preview in the settings another one.
final class SwitcherRenderer {
    static let panelCornerRadius: CGFloat = 14

    var panel: SwitcherPanel?
    var overlayView: SwitcherOverlayView?
    var effectView: NSVisualEffectView?
    var rowsCanvas: SwitcherRowsCanvasView?
    var titleOverlayView: SwitcherPassThroughOverlayView?
    var connectionView: SwitcherConnectionView?
    var renderedIconViewsByRowIndex: [Int: [SwitcherIconView]] = [:]
    var highlightedRowIndex: Int?
    var highlightedItemIndex: Int?
    var lastRenderedMetrics: SwitcherLayoutMetrics?

    private var rowPool: [SwitcherRowContainerView] = []
    private var titleOverlayPool: [SwitcherLabelField] = []
    private var titleTextCacheBySlot: [Int: String] = [:]
    private var titleFontSizeCacheBySlot: [Int: CGFloat] = [:]
    private var titleIsCurrentCacheBySlot: [Int: Bool] = [:]
    private var activeRowCount = 0

    func clearRenderedState() {
        renderedIconViewsByRowIndex.removeAll(keepingCapacity: true)
        highlightedRowIndex = nil
        highlightedItemIndex = nil
        lastRenderedMetrics = nil
    }

    func beginRenderPass() {
        renderedIconViewsByRowIndex.removeAll(keepingCapacity: true)
        activeRowCount = 0
    }

    func dequeueRowView(at slot: Int) -> SwitcherRowContainerView? {
        guard let rowsCanvas else {
            return nil
        }
        while rowPool.count <= slot {
            let rowView = SwitcherRowContainerView()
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

    func configureTitleOverlay(
        at slot: Int,
        text: String,
        attributedTitle: NSAttributedString,
        appearance: SwitcherRowAppearance,
        isCurrent: Bool,
        toolTip: String?,
        onClick: (() -> Void)?
    ) {
        guard let titleOverlayView else {
            return
        }
        while titleOverlayPool.count <= slot {
            let title = SwitcherLabelField(labelWithString: "")
            title.translatesAutoresizingMaskIntoConstraints = true
            title.alignment = .center
            title.wantsLayer = true
            title.layer?.zPosition = 10_001
            title.isHidden = true
            titleOverlayView.addSubview(title)
            titleOverlayPool.append(title)
        }
        let title = titleOverlayPool[slot], fontSize = appearance.titleFont.pointSize
        if title.isHidden {
            title.isHidden = false
        }
        if titleTextCacheBySlot[slot] != text ||
            titleFontSizeCacheBySlot[slot] != fontSize ||
            titleIsCurrentCacheBySlot[slot] != isCurrent {
            titleTextCacheBySlot[slot] = text
            titleFontSizeCacheBySlot[slot] = fontSize
            titleIsCurrentCacheBySlot[slot] = isCurrent
            title.attributedStringValue = Self.centered(attributedTitle)
            title.alphaValue = isCurrent ? 1 : appearance.dimmed
        }
        title.onClick = onClick
        // Beside the title of the current row, a click closes the switcher.
        title.clickWidth = isCurrent && onClick != nil ? ceil(attributedTitle.size().width) + 16 : nil
        if title.toolTip != toolTip {
            title.toolTip = toolTip
        }
    }

    /// Attributed strings ignore the alignment of their text field, so it has to be part of the text.
    private static func centered(_ title: NSAttributedString) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let centered = NSMutableAttributedString(attributedString: title)
        centered.addAttribute(
            .paragraphStyle,
            value: paragraph,
            range: NSRange(location: 0, length: centered.length)
        )
        return centered
    }

    func endRenderPass(metrics: SwitcherLayoutMetrics) {
        lastRenderedMetrics = metrics
        for slot in activeRowCount..<rowPool.count {
            if !rowPool[slot].isHidden {
                rowPool[slot].isHidden = true
            }
        }
        for slot in activeRowCount..<titleOverlayPool.count {
            if !titleOverlayPool[slot].isHidden {
                titleOverlayPool[slot].isHidden = true
            }
        }
        rowsCanvas?.activeRows = Array(rowPool.prefix(activeRowCount))
        rowsCanvas?.activeTitles = Array(titleOverlayPool.prefix(activeRowCount))
        rowsCanvas?.spacing = metrics.spacing
        connectionView?.lineWidth = metrics.spacing.line
        overlayView?.panelSize = NSSize(width: metrics.panelWidth, height: metrics.panelHeight)
        overlayView?.layout()
        rowsCanvas?.layoutRowsAndTitles()
    }

    func buildPanelIfNeeded(
        onScroll: @escaping (NSEvent) -> Void,
        onCancel: @escaping () -> Void,
        onMouseMoved: @escaping (NSEvent) -> Void
    ) {
        guard panel == nil else {
            return
        }

        let panel = SwitcherPanel(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.acceptsMouseMovedEvents = true
        // Above windows that always stay in front, and above the Dock.
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.onScroll = onScroll

        let effectView = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 560, height: 124))
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = Self.panelCornerRadius
        effectView.translatesAutoresizingMaskIntoConstraints = true

        let tintView = SwitcherBackdropTintView(frame: effectView.bounds)
        tintView.wantsLayer = true
        tintView.layer?.cornerRadius = Self.panelCornerRadius
        tintView.translatesAutoresizingMaskIntoConstraints = true
        effectView.addSubview(tintView)

        let overlayView = buildOverlay(around: effectView)
        overlayView.onCancel = onCancel
        overlayView.onScroll = onScroll
        overlayView.onMouseMoved = onMouseMoved
        panel.contentView = overlayView

        self.panel = panel
        self.effectView = effectView
    }

    /// Puts the lines, the rows and their titles into a view, and that into the middle of another one.
    func buildOverlay(around contentView: NSView) -> SwitcherOverlayView {
        let connectionView = SwitcherConnectionView(frame: contentView.bounds)
        let rowsCanvas = SwitcherRowsCanvasView(frame: contentView.bounds)
        let titleOverlayView = SwitcherPassThroughOverlayView(frame: contentView.bounds)
        titleOverlayView.wantsLayer = true
        titleOverlayView.layer?.zPosition = 10_000
        for view in [connectionView, rowsCanvas, titleOverlayView] {
            view.translatesAutoresizingMaskIntoConstraints = true
            contentView.addSubview(view)
        }

        let overlayView = SwitcherOverlayView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        overlayView.wantsLayer = true
        overlayView.addSubview(contentView)
        overlayView.switcherContentView = contentView

        self.overlayView = overlayView
        self.connectionView = connectionView
        self.rowsCanvas = rowsCanvas
        self.titleOverlayView = titleOverlayView
        return overlayView
    }
}
