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

private final class SwitcherAppGridButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

final class SwitcherAppGridItemView: NSView {
    private let item: SwitcherAppGridItem
    private let activateButton = SwitcherAppGridButton(title: "", target: nil, action: nil)
    private let imageView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let removeButton = NSButton(title: "", target: nil, action: nil)
    private let selectedBadge = NSImageView()
    private var isHovered = false

    override var isFlipped: Bool {
        true
    }

    init(item: SwitcherAppGridItem, size: NSSize) {
        self.item = item
        super.init(frame: NSRect(origin: .zero, size: size))
        configure()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()

        imageView.frame = NSRect(x: (bounds.width - 48) / 2, y: 8, width: 48, height: 48)
        titleField.frame = NSRect(x: 4, y: 60, width: bounds.width - 8, height: 30)
        removeButton.frame = NSRect(x: bounds.width - 24, y: 2, width: 22, height: 22)
        selectedBadge.frame = NSRect(x: 3, y: 3, width: 20, height: 20)
        activateButton.frame = bounds
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else {
            return nil
        }

        if !removeButton.isHidden,
           removeButton.frame.contains(point),
           item.onRemove != nil {
            return self
        }

        return item.onActivate == nil ? self : activateButton
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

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

    override func mouseEntered(with event: NSEvent) {
        (superview as? SwitcherAppGridView)?.itemViewDidEnterHover(self)
    }

    override func mouseExited(with event: NSEvent) {
        (superview as? SwitcherAppGridView)?.itemViewDidExitHover(self)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        spacesetsDebugLog(
            "itemView mouseDown title=\(item.title) id=\(item.id) point=\(NSStringFromPoint(point)) removeVisible=\(!removeButton.isHidden)",
            category: "SwitcherGrid"
        )
        if !removeButton.isHidden,
           removeButton.frame.contains(point),
           item.onRemove != nil {
            spacesetsDebugLog("itemView invoking remove title=\(item.title) id=\(item.id)", category: "SwitcherGrid")
            item.onRemove?()
            return
        }

        activateItem(nil)
    }

    private func configure() {
        wantsLayer = true
        layer?.cornerRadius = 8
        toolTip = item.toolTip ?? item.title
        setAccessibilityLabel(item.title)

        activateButton.isBordered = false
        activateButton.title = ""
        activateButton.target = self
        activateButton.action = #selector(activateItem(_:))
        activateButton.focusRingType = .none
        activateButton.toolTip = item.toolTip ?? item.title
        addSubview(activateButton)

        imageView.image = item.icon
        imageView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(imageView)

        titleField.stringValue = item.title
        titleField.font = .systemFont(ofSize: 10)
        titleField.textColor = .labelColor
        titleField.alignment = .center
        titleField.maximumNumberOfLines = 2
        titleField.lineBreakMode = .byTruncatingTail
        addSubview(titleField)

        selectedBadge.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Selected")
        selectedBadge.contentTintColor = .controlAccentColor
        selectedBadge.imageScaling = .scaleProportionallyUpOrDown
        selectedBadge.wantsLayer = true
        addSubview(selectedBadge)

        removeButton.bezelStyle = .circular
        removeButton.isBordered = false
        removeButton.toolTip = item.removeToolTip
        removeButton.target = nil
        removeButton.action = nil
        removeButton.isHidden = true
        removeButton.wantsLayer = true
        removeButton.layer?.cornerRadius = 11
        removeButton.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.94).cgColor
        removeButton.attributedTitle = NSAttributedString(
            string: "x",
            attributes: [
                .foregroundColor: NSColor.systemRed,
                .font: NSFont.boldSystemFont(ofSize: 13)
            ]
        )
        addSubview(removeButton)
        updateAppearance()
    }

    func setHovered(_ hovered: Bool) {
        guard isHovered != hovered else {
            return
        }
        isHovered = hovered
        updateAppearance()
    }

    private func updateAppearance() {
        if item.isHighlighted {
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(isHovered ? 0.30 : 0.22).cgColor
            layer?.borderColor = NSColor.controlAccentColor.cgColor
            layer?.borderWidth = 2
        } else {
            layer?.backgroundColor = isHovered ?
                NSColor.controlAccentColor.withAlphaComponent(0.10).cgColor :
                NSColor.clear.cgColor
            layer?.borderWidth = 0
        }
        selectedBadge.isHidden = !item.isHighlighted
        removeButton.isHidden = !isHovered || item.onRemove == nil
    }

    @objc private func activateItem(_ sender: Any?) {
        item.onActivate?()
    }
}
