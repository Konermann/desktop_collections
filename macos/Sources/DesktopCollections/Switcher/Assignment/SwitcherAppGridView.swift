import AppKit

struct SwitcherAppGridItem {
    var id: String
    var title: String
    var icon: NSImage?
    var isHighlighted = false
    var isRunning = true
    var toolTip: String?
    var removeToolTip: String?
    var renameToolTip: String?
    var onActivate: (() -> Void)?
    var onRename: (() -> Void)?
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

    private let gridLayout = SwitcherAppGridLayout()
    private var itemViews: [SwitcherAppGridItemView] = []
    private var heightConstraint: NSLayoutConstraint?
    private var lastLayoutWidth: CGFloat = -1
    private var lastLayoutItemCount = -1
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
        let widthChanged = abs(newSize.width - frame.width) > 0.5
        super.setFrameSize(newSize)
        guard widthChanged else {
            return
        }
        invalidateIntrinsicContentSize()
        updateHeight(for: newSize.width)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        updateHeight(for: bounds.width)
        layoutItems(width: bounds.width)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = superview.map { convert(point, from: $0) } ?? point
        guard bounds.contains(localPoint) else {
            return nil
        }

        layoutSubtreeIfNeeded()
        for itemView in itemViews.reversed() {
            if itemView.frame.contains(localPoint) {
                return self
            }
        }

        if items.isEmpty {
            return emptyLabel.hitTest(localPoint)
        }

        return nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if handleMouseDown(at: point) {
            return
        }

        super.mouseDown(with: event)
    }

    @discardableResult
    func handleMouseDown(at point: NSPoint) -> Bool {
        layoutSubtreeIfNeeded()
        guard let index = itemIndex(at: point),
              items.indices.contains(index) else {
            return false
        }

        let item = items[index]
        let localPoint = NSPoint(
            x: point.x - itemFrame(at: index, width: bounds.width).origin.x,
            y: point.y - itemFrame(at: index, width: bounds.width).origin.y
        )
        if item.onRemove != nil,
           removeButtonFrame.contains(localPoint) {
            item.onRemove?()
            return true
        }
        if item.onRename != nil,
           renameButtonFrame(for: item).contains(localPoint) {
            item.onRename?()
            return true
        }

        item.onActivate?()
        return true
    }

    @discardableResult
    func handleVisibleMouseDown(at point: NSPoint) -> Bool {
        guard pointIsVisibleThroughAncestors(point) else {
            return false
        }
        return handleMouseDown(at: point)
    }

    private func pointIsVisibleThroughAncestors(_ point: NSPoint) -> Bool {
        guard bounds.contains(point), visibleRect.contains(point) else {
            return false
        }

        var currentView: NSView = self
        var currentPoint = point
        while let parent = currentView.superview {
            currentPoint = currentView.convert(currentPoint, to: parent)
            guard parent.bounds.contains(currentPoint) else {
                return false
            }
            currentView = parent
        }
        return true
    }

    private func layoutItems(width: CGFloat) {
        let effectiveWidth = width > 0 ? width : 760
        let shouldUpdateFrames = abs(effectiveWidth - lastLayoutWidth) > 0.5 ||
            itemViews.count != lastLayoutItemCount
        if items.isEmpty {
            emptyLabel.frame = NSRect(x: 0, y: 0, width: effectiveWidth, height: 22)
            updateHeight(for: effectiveWidth)
            lastLayoutWidth = effectiveWidth
            lastLayoutItemCount = 0
            return
        }

        updateHeight(for: effectiveWidth)
        guard shouldUpdateFrames else {
            return
        }
        for (index, itemView) in itemViews.enumerated() {
            itemView.frame = itemFrame(at: index, width: effectiveWidth)
            itemView.needsLayout = true
        }
        lastLayoutWidth = effectiveWidth
        lastLayoutItemCount = itemViews.count
        syncHoverWithMouseLocation()
    }

    func calculatedHeight(for width: CGFloat) -> CGFloat {
        guard !items.isEmpty else {
            return emptyMessage.isEmpty ? 0 : 22
        }

        return gridLayout.height(itemCount: items.count, width: width)
    }

    private func configure() {
        translatesAutoresizingMaskIntoConstraints = false
        let heightConstraint = heightAnchor.constraint(equalToConstant: calculatedHeight(for: 760))
        heightConstraint.priority = .required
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
        lastLayoutWidth = -1
        lastLayoutItemCount = -1

        emptyLabel.isHidden = !items.isEmpty
        for item in items {
            let itemView = SwitcherAppGridItemView(item: item, size: gridLayout.itemSize)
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
              let index = itemIndex(at: point),
              itemViews.indices.contains(index) else {
            setHoveredItemView(nil)
            return
        }

        setHoveredItemView(itemViews[index])
    }

    private var removeButtonFrame: NSRect {
        NSRect(x: gridLayout.itemSize.width - 24, y: 2, width: 22, height: 22)
    }

    private func renameButtonFrame(for item: SwitcherAppGridItem) -> NSRect {
        let trailingOffset: CGFloat = item.onRemove == nil ? 24 : 48
        return NSRect(x: gridLayout.itemSize.width - trailingOffset, y: 2, width: 22, height: 22)
    }

    private func itemIndex(at point: NSPoint) -> Int? {
        itemViews.lastIndex { $0.frame.contains(point) }
    }

    private func itemFrame(at index: Int, width: CGFloat) -> NSRect {
        gridLayout.itemFrame(at: index, width: width)
    }

    private func updateHeight(for width: CGFloat) {
        let effectiveWidth = width > 0 ? width : 760
        let height = ceil(calculatedHeight(for: effectiveWidth))
        guard abs((heightConstraint?.constant ?? 0) - height) > 0.5 else {
            return
        }

        heightConstraint?.constant = height
        invalidateIntrinsicContentSize()
        invalidateContainerLayout()
        (enclosingScrollView as? TabScrollView)?.scheduleDocumentRelayout()
    }

    private func invalidateContainerLayout() {
        var ancestor = superview
        while let view = ancestor {
            if let group = view as? WidthAwareSettingsGroupView {
                group.refreshLayoutForCurrentWidth()
                return
            }
            if view is NSStackView || view is NSBox || view is TabDocumentView {
                view.invalidateIntrinsicContentSize()
            }
            view.needsLayout = true
            if view is TabDocumentView {
                break
            }
            ancestor = view.superview
        }
    }

}
