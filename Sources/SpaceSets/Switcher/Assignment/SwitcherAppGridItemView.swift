import AppKit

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
    private let renameButton = NSButton(title: "", target: nil, action: nil)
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
        let renameTrailingOffset: CGFloat = item.onRemove == nil ? 24 : 48
        renameButton.frame = NSRect(x: bounds.width - renameTrailingOffset, y: 2, width: 22, height: 22)
        selectedBadge.frame = NSRect(x: 3, y: 3, width: 20, height: 20)
        activateButton.frame = bounds
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = superview.map { convert(point, from: $0) } ?? point
        guard bounds.contains(localPoint) else {
            return nil
        }

        if !removeButton.isHidden,
           removeButton.frame.contains(localPoint),
           item.onRemove != nil {
            return self
        }
        if !renameButton.isHidden,
           renameButton.frame.contains(localPoint),
           item.onRename != nil {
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
        if !removeButton.isHidden,
           removeButton.frame.contains(point),
           item.onRemove != nil {
            item.onRemove?()
            return
        }
        if !renameButton.isHidden,
           renameButton.frame.contains(point),
           item.onRename != nil {
            item.onRename?()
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
        imageView.alphaValue = item.isRunning ? 1 : 0.55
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

        renameButton.bezelStyle = .circular
        renameButton.isBordered = false
        renameButton.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: "Rename App")
        renameButton.contentTintColor = .secondaryLabelColor
        renameButton.imageScaling = .scaleProportionallyDown
        renameButton.toolTip = item.renameToolTip
        renameButton.target = nil
        renameButton.action = nil
        renameButton.isHidden = true
        renameButton.wantsLayer = true
        renameButton.layer?.cornerRadius = 11
        renameButton.layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.94).cgColor
        addSubview(renameButton)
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
        renameButton.isHidden = !isHovered || item.onRename == nil
    }

    @objc private func activateItem(_ sender: Any?) {
        item.onActivate?()
    }
}
