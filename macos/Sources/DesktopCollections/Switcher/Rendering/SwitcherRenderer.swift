import AppKit
import Foundation

final class SwitcherRenderer {
    var panel: SwitcherPanel?
    var overlayView: SwitcherOverlayView?
    var effectView: NSVisualEffectView?
    var rowsCanvas: SwitcherRowsCanvasView?
    var titleOverlayView: SwitcherPassThroughOverlayView?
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
        fontSize: CGFloat,
        isCurrent: Bool,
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
        let title = titleOverlayPool[slot]
        if title.isHidden {
            title.isHidden = false
        }
        if titleTextCacheBySlot[slot] != text ||
            titleFontSizeCacheBySlot[slot] != fontSize ||
            titleIsCurrentCacheBySlot[slot] != isCurrent {
            titleTextCacheBySlot[slot] = text
            titleFontSizeCacheBySlot[slot] = fontSize
            titleIsCurrentCacheBySlot[slot] = isCurrent
            title.attributedStringValue = attributedTitle
            title.alphaValue = isCurrent ? 1 : 0.36
        }
        title.onClick = onClick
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
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.onScroll = onScroll

        let overlayView = SwitcherOverlayView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        overlayView.wantsLayer = true
        overlayView.layer?.backgroundColor = NSColor.clear.cgColor
        overlayView.onCancel = onCancel
        overlayView.onScroll = onScroll
        overlayView.onMouseMoved = onMouseMoved
        panel.contentView = overlayView

        let effectView = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 560, height: 124))
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = 14
        effectView.translatesAutoresizingMaskIntoConstraints = true

        let rowsCanvas = SwitcherRowsCanvasView(frame: effectView.bounds)
        rowsCanvas.translatesAutoresizingMaskIntoConstraints = true
        effectView.addSubview(rowsCanvas)

        let titleOverlayView = SwitcherPassThroughOverlayView(frame: effectView.bounds)
        titleOverlayView.wantsLayer = true
        titleOverlayView.layer?.zPosition = 10_000
        titleOverlayView.translatesAutoresizingMaskIntoConstraints = true
        effectView.addSubview(titleOverlayView)

        overlayView.addSubview(effectView)
        overlayView.switcherContentView = effectView

        self.panel = panel
        self.overlayView = overlayView
        self.effectView = effectView
        self.rowsCanvas = rowsCanvas
        self.titleOverlayView = titleOverlayView
    }
}
