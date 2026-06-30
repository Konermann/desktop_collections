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

    override var intrinsicContentSize: NSSize {
        let width = bounds.width > 0 ? bounds.width : 760
        return NSSize(width: NSView.noIntrinsicMetric, height: calculatedHeight(for: width))
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        invalidateIntrinsicContentSize()
        layoutItems(width: newSize.width)
    }

    override func layout() {
        super.layout()
        layoutItems(width: bounds.width)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else {
            return nil
        }

        layoutItems(width: bounds.width)
        for itemView in itemViews.reversed() {
            let itemPoint = convert(point, to: itemView)
            if let hitView = itemView.hitTest(itemPoint) {
                return hitView
            }
        }

        if items.isEmpty {
            let labelPoint = convert(point, to: emptyLabel)
            return emptyLabel.hitTest(labelPoint)
        }

        return nil
    }

    private func layoutItems(width: CGFloat) {
        if items.isEmpty {
            emptyLabel.frame = NSRect(x: 0, y: 0, width: width, height: 22)
            return
        }

        let columns = columnCount(for: width)
        for (index, itemView) in itemViews.enumerated() {
            let column = index % columns
            let row = index / columns
            let x = CGFloat(column) * (itemSize.width + itemSpacing)
            let y = CGFloat(row) * (itemSize.height + itemSpacing)
            itemView.frame = NSRect(origin: NSPoint(x: x, y: y), size: itemSize)
            itemView.needsLayout = true
            itemView.layoutSubtreeIfNeeded()
        }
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

        emptyLabel.isHidden = !items.isEmpty
        for item in items {
            let itemView = SwitcherAppGridItemView(item: item, size: itemSize)
            addSubview(itemView)
            itemViews.append(itemView)
        }

        invalidateIntrinsicContentSize()
        layoutItems(width: bounds.width > 0 ? bounds.width : 760)
    }

    private func columnCount(for width: CGFloat) -> Int {
        let effectiveWidth = max(width, itemSize.width)
        return max(1, Int((effectiveWidth + itemSpacing) / (itemSize.width + itemSpacing)))
    }
}

final class SwitcherAppGridItemView: NSView {
    private let item: SwitcherAppGridItem
    private let imageView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let removeButton = NSButton(title: "", target: nil, action: nil)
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
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else {
            return nil
        }

        let removePoint = convert(point, to: removeButton)
        if !removeButton.isHidden,
           removeButton.bounds.contains(removePoint) {
            return removeButton
        }

        return self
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
        setHovered(true)
    }

    override func mouseExited(with event: NSEvent) {
        setHovered(false)
    }

    override func mouseDown(with event: NSEvent) {
        item.onActivate?()
    }

    private func configure() {
        wantsLayer = true
        layer?.cornerRadius = 8
        toolTip = item.toolTip ?? item.title
        setAccessibilityLabel(item.title)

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

        removeButton.bezelStyle = .circular
        removeButton.isBordered = false
        removeButton.toolTip = item.removeToolTip
        removeButton.target = self
        removeButton.action = #selector(removeItem(_:))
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

    private func setHovered(_ hovered: Bool) {
        isHovered = hovered
        updateAppearance()
    }

    private func updateAppearance() {
        if item.isHighlighted {
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(isHovered ? 0.22 : 0.16).cgColor
            layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.80).cgColor
            layer?.borderWidth = 1.5
        } else {
            layer?.backgroundColor = isHovered ?
                NSColor.controlAccentColor.withAlphaComponent(0.10).cgColor :
                NSColor.clear.cgColor
            layer?.borderWidth = 0
        }
        removeButton.isHidden = !isHovered || item.onRemove == nil
    }

    @objc private func removeItem(_ sender: Any?) {
        item.onRemove?()
    }
}
