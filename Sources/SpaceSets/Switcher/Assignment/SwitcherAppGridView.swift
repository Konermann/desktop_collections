import AppKit

struct SwitcherAppGridItem {
    var id: String
    var title: String
    var icon: NSImage?
    var isHighlighted = false
    var toolTip: String?
    var removeToolTip: String?
    var onActivate: (() -> Void)?
    var onRemove: (() -> Void)?
}

final class SwitcherAppGridView: NSView {
    var items: [SwitcherAppGridItem] = [] {
        didSet {
            rebuildItems()
        }
    }

    var emptyMessage = "" {
        didSet {
            emptyLabel.stringValue = emptyMessage
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }

    private let itemSize = NSSize(width: 82, height: 96)
    private let itemSpacing: CGFloat = 10
    private var itemViews: [SwitcherAppGridItemView] = []
    private var heightConstraint: NSLayoutConstraint?
    private var lastHitTestLogTime: TimeInterval = 0
    private weak var hoveredItemView: SwitcherAppGridItemView?
    private weak var observedClipView: NSClipView?
    private var scrollBoundsObserver: NSObjectProtocol?
    private let emptyLabel = NSTextField(labelWithString: "")

    override var isFlipped: Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    deinit {
        uninstallScrollBoundsObserver()
    }

    override var intrinsicContentSize: NSSize {
        let width = bounds.width > 0 ? bounds.width : 760
        return NSSize(width: NSView.noIntrinsicMetric, height: calculatedHeight(for: width))
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        installScrollBoundsObserver()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installScrollBoundsObserver()
        syncHoverWithMouseLocation()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        invalidateIntrinsicContentSize()
        updateHeight(for: newSize.width)
        layoutItems(width: newSize.width)
    }

    override func layout() {
        super.layout()
        updateHeight(for: bounds.width)
        layoutItems(width: bounds.width)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else {
            return nil
        }

        layoutItems(width: bounds.width)
        for itemView in itemViews.reversed() {
            if itemView.frame.contains(point) {
                logHitTest(point: point, result: "item frame=\(NSStringFromRect(itemView.frame))")
                return self
            }
        }

        if items.isEmpty {
            let labelPoint = convert(point, to: emptyLabel)
            logHitTest(point: point, result: "empty label")
            return emptyLabel.hitTest(labelPoint)
        }

        logHitTest(point: point, result: "nil")
        return nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if handleMouseDown(at: point, source: "grid-mouseDown") {
            return
        }

        super.mouseDown(with: event)
    }

    @discardableResult
    func handleMouseDown(at point: NSPoint, source: String) -> Bool {
        guard let index = itemIndex(at: point),
              items.indices.contains(index) else {
            spacesetsDebugLog(
                "\(source) no item point=\(NSStringFromPoint(point)) bounds=\(NSStringFromRect(bounds)) items=\(items.count)",
                category: "SwitcherGrid"
            )
            return false
        }

        let item = items[index]
        let localPoint = NSPoint(
            x: point.x - itemFrame(at: index, width: bounds.width).origin.x,
            y: point.y - itemFrame(at: index, width: bounds.width).origin.y
        )
        spacesetsDebugLog(
            "\(source) index=\(index) title=\(item.title) id=\(item.id) point=\(NSStringFromPoint(point)) local=\(NSStringFromPoint(localPoint)) activate=\(item.onActivate != nil) remove=\(item.onRemove != nil) bounds=\(NSStringFromRect(bounds))",
            category: "SwitcherGrid"
        )
        if item.onRemove != nil,
           removeButtonFrame.contains(localPoint) {
            spacesetsDebugLog("\(source) invoking remove title=\(item.title) id=\(item.id)", category: "SwitcherGrid")
            item.onRemove?()
            return true
        }

        spacesetsDebugLog("\(source) invoking activate title=\(item.title) id=\(item.id)", category: "SwitcherGrid")
        item.onActivate?()
        return true
    }

    private func layoutItems(width: CGFloat) {
        if items.isEmpty {
            emptyLabel.frame = NSRect(x: 0, y: 0, width: width, height: 22)
            updateHeight(for: width)
            return
        }

        updateHeight(for: width)
        let columns = columnCount(for: width)
        for (index, itemView) in itemViews.enumerated() {
            itemView.frame = itemFrame(at: index, width: width, columns: columns)
            itemView.needsLayout = true
            itemView.layoutSubtreeIfNeeded()
        }
        syncHoverWithMouseLocation()
    }

    func calculatedHeight(for width: CGFloat) -> CGFloat {
        guard !items.isEmpty else {
            return emptyMessage.isEmpty ? 0 : 22
        }

        let rows = Int(ceil(Double(items.count) / Double(columnCount(for: width))))
        return CGFloat(rows) * itemSize.height + CGFloat(max(0, rows - 1)) * itemSpacing
    }

    private func configure() {
        translatesAutoresizingMaskIntoConstraints = false
        let heightConstraint = heightAnchor.constraint(equalToConstant: calculatedHeight(for: 760))
        heightConstraint.priority = .defaultHigh
        heightConstraint.isActive = true
        self.heightConstraint = heightConstraint

        emptyLabel.isSelectable = true
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 12)
        addSubview(emptyLabel)
        rebuildItems()
    }

    private func rebuildItems() {
        for itemView in itemViews {
            itemView.removeFromSuperview()
        }
        itemViews.removeAll()
        hoveredItemView = nil

        emptyLabel.isHidden = !items.isEmpty
        for item in items {
            let itemView = SwitcherAppGridItemView(item: item, size: itemSize)
            addSubview(itemView)
            itemViews.append(itemView)
        }

        invalidateIntrinsicContentSize()
        updateHeight(for: bounds.width > 0 ? bounds.width : 760)
        layoutItems(width: bounds.width > 0 ? bounds.width : 760)
    }

    private func installScrollBoundsObserver() {
        let clipView = enclosingScrollView?.contentView
        guard observedClipView !== clipView else {
            return
        }

        uninstallScrollBoundsObserver()
        guard let clipView else {
            return
        }

        clipView.postsBoundsChangedNotifications = true
        observedClipView = clipView
        scrollBoundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: clipView,
            queue: .main
        ) { [weak self] _ in
            self?.syncHoverWithMouseLocation()
        }
    }

    private func uninstallScrollBoundsObserver() {
        if let scrollBoundsObserver {
            NotificationCenter.default.removeObserver(scrollBoundsObserver)
            self.scrollBoundsObserver = nil
        }
        observedClipView = nil
    }

    func itemViewDidEnterHover(_ itemView: SwitcherAppGridItemView) {
        setHoveredItemView(itemView)
    }

    func itemViewDidExitHover(_ itemView: SwitcherAppGridItemView) {
        guard hoveredItemView === itemView else {
            itemView.setHovered(false)
            return
        }

        setHoveredItemView(nil)
    }

    private func setHoveredItemView(_ itemView: SwitcherAppGridItemView?) {
        guard hoveredItemView !== itemView else {
            itemView?.setHovered(true)
            return
        }

        hoveredItemView?.setHovered(false)
        hoveredItemView = itemView
        itemView?.setHovered(true)
    }

    private func syncHoverWithMouseLocation() {
        guard let window else {
            setHoveredItemView(nil)
            return
        }

        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard bounds.contains(point),
              let index = itemIndexWithoutLogging(at: point),
              itemViews.indices.contains(index) else {
            setHoveredItemView(nil)
            return
        }

        setHoveredItemView(itemViews[index])
    }

    private func columnCount(for width: CGFloat) -> Int {
        let effectiveWidth = max(width, itemSize.width)
        return max(1, Int((effectiveWidth + itemSpacing) / (itemSize.width + itemSpacing)))
    }

    private var removeButtonFrame: NSRect {
        NSRect(x: itemSize.width - 24, y: 2, width: 22, height: 22)
    }

    private func itemIndex(at point: NSPoint) -> Int? {
        guard !items.isEmpty else {
            spacesetsDebugLog("itemIndex nil: no items point=\(NSStringFromPoint(point))", category: "SwitcherGrid")
            return nil
        }

        let columns = columnCount(for: bounds.width)
        let column = Int(point.x / (itemSize.width + itemSpacing))
        let row = Int(point.y / (itemSize.height + itemSpacing))
        guard column >= 0,
              column < columns,
              row >= 0 else {
            spacesetsDebugLog(
                "itemIndex nil: row/column out of bounds point=\(NSStringFromPoint(point)) row=\(row) column=\(column) columns=\(columns) bounds=\(NSStringFromRect(bounds))",
                category: "SwitcherGrid"
            )
            return nil
        }

        let index = row * columns + column
        guard items.indices.contains(index),
              itemFrame(at: index, width: bounds.width, columns: columns).contains(point) else {
            spacesetsDebugLog(
                "itemIndex nil: frame miss point=\(NSStringFromPoint(point)) index=\(index) items=\(items.count) columns=\(columns) frame=\(items.indices.contains(index) ? NSStringFromRect(itemFrame(at: index, width: bounds.width, columns: columns)) : "<invalid>")",
                category: "SwitcherGrid"
            )
            return nil
        }
        return index
    }

    private func itemIndexWithoutLogging(at point: NSPoint) -> Int? {
        guard !items.isEmpty else {
            return nil
        }

        let columns = columnCount(for: bounds.width)
        let column = Int(point.x / (itemSize.width + itemSpacing))
        let row = Int(point.y / (itemSize.height + itemSpacing))
        guard column >= 0,
              column < columns,
              row >= 0 else {
            return nil
        }

        let index = row * columns + column
        guard items.indices.contains(index),
              itemFrame(at: index, width: bounds.width, columns: columns).contains(point) else {
            return nil
        }
        return index
    }

    private func itemFrame(at index: Int, width: CGFloat, columns existingColumns: Int? = nil) -> NSRect {
        let columns = existingColumns ?? columnCount(for: width)
        let column = index % columns
        let row = index / columns
        let x = CGFloat(column) * (itemSize.width + itemSpacing)
        let y = CGFloat(row) * (itemSize.height + itemSpacing)
        return NSRect(origin: NSPoint(x: x, y: y), size: itemSize)
    }

    private func updateHeight(for width: CGFloat) {
        let effectiveWidth = width > 0 ? width : 760
        let height = ceil(calculatedHeight(for: effectiveWidth))
        guard abs((heightConstraint?.constant ?? 0) - height) > 0.5 else {
            return
        }

        heightConstraint?.constant = height
    }

    private func logHitTest(point: NSPoint, result: String) {
        guard NSEvent.pressedMouseButtons != 0 else {
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastHitTestLogTime > 0.15 else {
            return
        }

        lastHitTestLogTime = now
        spacesetsDebugLog(
            "hitTest point=\(NSStringFromPoint(point)) result=\(result) bounds=\(NSStringFromRect(bounds)) items=\(items.count)",
            category: "SwitcherGrid"
        )
    }
}
