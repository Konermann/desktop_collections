import AppKit
import QuartzCore

struct SwitcherIconTileConfiguration {
    var name: String
    var image: NSImage?
    var imageAlpha: CGFloat
    var imageSize: CGFloat
    var placementNote: String
    var placementFont: NSFont
    var placementColor: NSColor
    var placementMaxLines: Int
    var badgeText: String?
    var badgeFont: NSFont
    var tileAlpha: CGFloat
    var isSelected: Bool
    var isMisplaced: Bool
    var showsGreenAccent: Bool
    var showsEverywhereOpenWindowAccent: Bool
    var toolTip: String
    var accessibilityLabel: String
    var appearance: SwitcherRowAppearance
    var onClick: (() -> Void)?
    var onHover: (() -> Void)?
    var onMouseMoved: ((NSEvent) -> Void)?
}

final class SwitcherIconView: NSView, NSViewToolTipOwner {
    static let everywhereOpenWindowColor = NSColor(
        calibratedRed: 0.08,
        green: 0.24,
        blue: 0.52,
        alpha: 1
    )

    private let selectionLayer = CALayer()
    private let accentLayer = CALayer()
    private let imageView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let placementLabel = NSTextField(labelWithString: "")
    private let badgeLabel = SwitcherLabelField(labelWithString: "")

    private var currentImageSize: CGFloat = 64
    private var currentAppearance: SwitcherRowAppearance?
    private var currentName = ""
    private var currentPlacementNote = ""
    private var currentPlacementMaxLines = 1
    private var currentBadgeText: String?
    private var currentToolTip = ""
    private var currentAccessibilityLabel = ""
    private var currentTileAlpha: CGFloat = 1
    private var currentImageAlpha: CGFloat = 1
    private var lastLayoutBounds: NSRect = .zero
    private var lastTrackingBounds: NSRect = .zero
    private var needsChildLayout = true

    var isSelected = false {
        didSet {
            if isSelected != oldValue {
                setAccessibilitySelected(isSelected)
                updateHighlightLayers()
                updateBadgeColor()
            }
        }
    }
    var isMisplaced = false {
        didSet {
            if isMisplaced != oldValue {
                updateHighlightLayers()
            }
        }
    }
    var showsGreenAccent = false {
        didSet {
            if showsGreenAccent != oldValue {
                updateHighlightLayers()
            }
        }
    }
    var showsEverywhereOpenWindowAccent = false {
        didSet {
            if showsEverywhereOpenWindowAccent != oldValue {
                updateHighlightLayers()
            }
        }
    }
    var onClick: (() -> Void)?
    var onHover: (() -> Void)?
    var onMouseMoved: ((NSEvent) -> Void)?

    override var isFlipped: Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupSubviews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupSubviews()
    }

    private func setupSubviews() {
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = true
        setAccessibilityElement(true)
        setAccessibilityRole(.button)

        selectionLayer.cornerRadius = 12
        selectionLayer.isHidden = true
        accentLayer.cornerRadius = 12
        accentLayer.isHidden = true
        layer?.addSublayer(selectionLayer)
        layer?.addSublayer(accentLayer)

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = true
        addSubview(imageView)

        nameLabel.textColor = .labelColor
        nameLabel.alignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.maximumNumberOfLines = 1
        nameLabel.translatesAutoresizingMaskIntoConstraints = true
        addSubview(nameLabel)

        placementLabel.alignment = .center
        placementLabel.lineBreakMode = .byTruncatingTail
        placementLabel.maximumNumberOfLines = 1
        placementLabel.translatesAutoresizingMaskIntoConstraints = true
        addSubview(placementLabel)

        badgeLabel.alignment = .right
        badgeLabel.translatesAutoresizingMaskIntoConstraints = true
        badgeLabel.isHidden = true
        addSubview(badgeLabel)
    }

    func configure(_ config: SwitcherIconTileConfiguration) {
        onClick = config.onClick
        onHover = config.onHover
        onMouseMoved = config.onMouseMoved

        var highlightChanged = false
        if isSelected != config.isSelected {
            isSelected = config.isSelected
            highlightChanged = true
        }
        if isMisplaced != config.isMisplaced {
            isMisplaced = config.isMisplaced
            highlightChanged = true
        }
        if showsGreenAccent != config.showsGreenAccent {
            showsGreenAccent = config.showsGreenAccent
            highlightChanged = true
        }
        if showsEverywhereOpenWindowAccent != config.showsEverywhereOpenWindowAccent {
            showsEverywhereOpenWindowAccent = config.showsEverywhereOpenWindowAccent
            highlightChanged = true
        }
        if highlightChanged {
            updateHighlightLayers()
        }

        if currentTileAlpha != config.tileAlpha {
            currentTileAlpha = config.tileAlpha
            alphaValue = config.tileAlpha
        }
        if currentImageAlpha != config.imageAlpha {
            currentImageAlpha = config.imageAlpha
            imageView.alphaValue = config.imageAlpha
        }
        if imageView.image !== config.image {
            imageView.image = config.image
        }

        var layoutChanged = false
        if currentImageSize != config.imageSize {
            currentImageSize = config.imageSize
            layoutChanged = true
        }
        if currentAppearance?.appNameLabelWidth != config.appearance.appNameLabelWidth ||
            currentAppearance?.placementLabelWidth != config.appearance.placementLabelWidth ||
            currentAppearance?.contentSpacing != config.appearance.contentSpacing ||
            currentAppearance?.appNameFont.pointSize != config.appearance.appNameFont.pointSize ||
            currentAppearance?.placementFontSize != config.appearance.placementFontSize {
            currentAppearance = config.appearance
            layoutChanged = true
        }

        if currentName != config.name {
            currentName = config.name
            nameLabel.stringValue = config.name
        }
        if nameLabel.font !== config.appearance.appNameFont {
            nameLabel.font = config.appearance.appNameFont
            layoutChanged = true
        }

        if currentPlacementNote != config.placementNote {
            currentPlacementNote = config.placementNote
            placementLabel.stringValue = config.placementNote
            if currentPlacementMaxLines > 1 {
                layoutChanged = true
            }
        }
        if placementLabel.font !== config.placementFont {
            placementLabel.font = config.placementFont
            layoutChanged = true
        }
        if placementLabel.textColor != config.placementColor {
            placementLabel.textColor = config.placementColor
        }
        if currentPlacementMaxLines != config.placementMaxLines {
            currentPlacementMaxLines = config.placementMaxLines
            placementLabel.maximumNumberOfLines = config.placementMaxLines
            layoutChanged = true
        }

        if currentBadgeText != config.badgeText {
            currentBadgeText = config.badgeText
            if let badgeText = config.badgeText {
                badgeLabel.stringValue = badgeText
                badgeLabel.isHidden = false
            } else {
                badgeLabel.isHidden = true
            }
            layoutChanged = true
        }
        if config.badgeText != nil {
            if badgeLabel.font !== config.badgeFont {
                badgeLabel.font = config.badgeFont
                layoutChanged = true
            }
            updateBadgeColor()
        }

        currentAccessibilityLabel = config.accessibilityLabel
        currentToolTip = config.toolTip

        if layoutChanged {
            needsChildLayout = true
            needsLayout = true
        }
    }

    func applyLayoutIfNeeded() {
        if needsChildLayout || lastLayoutBounds != bounds {
            layout()
        }
    }

    override func layout() {
        super.layout()
        guard let appearance = currentAppearance else {
            return
        }
        lastLayoutBounds = bounds
        needsChildLayout = false

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let highlightFrame = bounds.insetBy(dx: 3, dy: 3)
        selectionLayer.frame = highlightFrame
        accentLayer.frame = highlightFrame
        CATransaction.commit()

        let spacing = appearance.contentSpacing
        let nameLineHeight = ceil(appearance.appNameFont.ascender - appearance.appNameFont.descender + 2)
        let placementFont = placementLabel.font ?? NSFont.systemFont(ofSize: appearance.placementFontSize)
        let singlePlacementLineHeight = ceil(placementFont.ascender - placementFont.descender + 2)
        let placementHeight: CGFloat
        if currentPlacementNote.isEmpty {
            placementHeight = 0
        } else if currentPlacementMaxLines > 1 && currentPlacementNote.count > 12 {
            placementHeight = singlePlacementLineHeight * 2
        } else {
            placementHeight = singlePlacementLineHeight
        }

        let totalHeight = currentImageSize + spacing + nameLineHeight +
            (placementHeight > 0 ? spacing + placementHeight : 0)
        var y = floor((bounds.height - totalHeight) / 2)

        let imageX = floor((bounds.width - currentImageSize) / 2)
        imageView.frame = NSRect(x: imageX, y: y, width: currentImageSize, height: currentImageSize)
        y += currentImageSize + spacing

        let nameWidth = min(bounds.width - 4, appearance.appNameLabelWidth)
        let nameX = floor((bounds.width - nameWidth) / 2)
        nameLabel.frame = NSRect(x: nameX, y: y, width: nameWidth, height: nameLineHeight)
        y += nameLineHeight + spacing

        let placementWidth = min(bounds.width - 4, appearance.placementLabelWidth)
        let placementX = floor((bounds.width - placementWidth) / 2)
        placementLabel.frame = NSRect(x: placementX, y: y, width: placementWidth, height: placementHeight)

        if !badgeLabel.isHidden {
            let badgeFont = badgeLabel.font ?? NSFont.monospacedDigitSystemFont(ofSize: 8, weight: .semibold)
            let badgeHeight = ceil(badgeFont.ascender - badgeFont.descender + 2)
            let badgeWidth: CGFloat = 18
            badgeLabel.frame = NSRect(
                x: bounds.width - badgeWidth - 6,
                y: 4,
                width: badgeWidth,
                height: badgeHeight
            )
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHighlightLayers()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard lastTrackingBounds != bounds else {
            return
        }
        lastTrackingBounds = bounds
        for trackingArea in trackingAreas {
            removeTrackingArea(trackingArea)
        }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
        removeAllToolTips()
        if !bounds.isEmpty {
            addToolTip(bounds, owner: self, userData: nil)
        }
    }

    override func accessibilityLabel() -> String? {
        currentAccessibilityLabel
    }

    func view(
        _ view: NSView,
        stringForToolTip tag: NSView.ToolTipTag,
        point: NSPoint,
        userData data: UnsafeMutableRawPointer?
    ) -> String {
        currentToolTip
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, bounds.contains(point) else {
            return nil
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?()
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseMoved?(event)
    }

    override func mouseDragged(with event: NSEvent) {
        onMouseMoved?(event)
    }

    private func updateBadgeColor() {
        guard !badgeLabel.isHidden else {
            return
        }
        badgeLabel.textColor = NSColor.secondaryLabelColor.withAlphaComponent(isSelected ? 0.9 : 0.65)
    }

    private func updateHighlightLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if isSelected {
            selectionLayer.isHidden = false
            selectionLayer.backgroundColor = NSColor.controlAccentColor
                .withAlphaComponent(isMisplaced ? 0.18 : 0.22)
                .cgColor
        } else {
            selectionLayer.isHidden = true
        }

        if isMisplaced {
            accentLayer.isHidden = false
            accentLayer.backgroundColor = NSColor.systemRed
                .withAlphaComponent(isSelected ? 0.28 : 0.18)
                .cgColor
            accentLayer.borderColor = NSColor.systemRed.withAlphaComponent(0.78).cgColor
            accentLayer.borderWidth = 1.5
        } else if showsGreenAccent {
            accentLayer.isHidden = false
            accentLayer.backgroundColor = NSColor.systemGreen
                .withAlphaComponent(isSelected ? 0.16 : 0.10)
                .cgColor
            accentLayer.borderColor = NSColor.systemGreen.withAlphaComponent(0.55).cgColor
            accentLayer.borderWidth = 1
        } else if showsEverywhereOpenWindowAccent {
            accentLayer.isHidden = false
            accentLayer.backgroundColor = Self.everywhereOpenWindowColor
                .withAlphaComponent(isSelected ? 0.24 : 0.16)
                .cgColor
            accentLayer.borderColor = Self.everywhereOpenWindowColor.withAlphaComponent(0.82).cgColor
            accentLayer.borderWidth = 1
        } else {
            accentLayer.isHidden = true
        }

        CATransaction.commit()
    }
}
