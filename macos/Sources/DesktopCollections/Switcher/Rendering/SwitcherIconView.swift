import AppKit
import QuartzCore

struct SwitcherIconTileConfiguration {
    var name: String
    var image: NSImage?
    var imageAlpha: CGFloat
    var imageSize: CGFloat
    var note: String
    var noteFont: NSFont
    var mark: SwitcherAppPlacementStatus.Mark
    var badgeText: String?
    var badgeFont: NSFont
    var tileAlpha: CGFloat
    var isSelected: Bool
    // Most of the time nobody asks for these texts.
    var toolTip: () -> String
    var accessibilityLabel: () -> String
    var appearance: SwitcherRowAppearance
    var onClick: (() -> Void)?
    var onHover: (() -> Void)?
    var onMouseMoved: ((NSEvent) -> Void)?
}

final class SwitcherIconView: NSView, NSViewToolTipOwner {
    /// Blue for shared Quick Access apps. Follows the appearance so text, borders and connection
    /// lines stay readable on both the light and the dark panel.
    static let everywhereOpenWindowColor = NSColor(name: "switcherQuickAccess") { appearance in
        appearance.isDark ?
            NSColor(calibratedRed: 0.42, green: 0.67, blue: 1, alpha: 1) :
            NSColor(calibratedRed: 0.08, green: 0.24, blue: 0.52, alpha: 1)
    }

    private static let badgeColor = numberColor("switcherNumber", alpha: 0.65)
    private static let selectedBadgeColor = numberColor("switcherSelectedNumber", alpha: 0.9)

    private static func numberColor(_ name: String, alpha: CGFloat) -> NSColor {
        NSColor(name: name) { NSColor(white: $0.isDark ? 1 : 0, alpha: alpha) }
    }

    /// How a mark colors the tile.
    private struct Accent {
        var color: NSColor
        var fill: CGFloat
        var selectedFill: CGFloat
        var border: CGFloat
        var borderWidth: CGFloat

        init?(_ mark: SwitcherAppPlacementStatus.Mark) {
            switch mark {
            case .none:
                return nil
            case .red:
                (color, fill, selectedFill, border, borderWidth) = (.systemRed, 0.18, 0.28, 0.78, 1.5)
            case .green:
                (color, fill, selectedFill, border, borderWidth) = (.systemGreen, 0.10, 0.16, 0.55, 1)
            case .blue:
                (color, fill, selectedFill, border, borderWidth) = (everywhereOpenWindowColor, 0.16, 0.24, 0.82, 1)
            }
        }
    }

    private let selectionLayer = CALayer()
    private let accentLayer = CALayer()
    /// Not an image view, because that prepares a placeholder for every new icon, which used to be
    /// most of the time needed to open the switcher.
    let imageLayer = CALayer()
    private let nameLabel = SwitcherText()
    private let noteLabel = SwitcherText()
    private let badgeLabel = SwitcherText()

    private var currentImage: NSImage?
    private var currentImageSize: CGFloat = 64
    private var currentAppearance: SwitcherRowAppearance?
    private var currentName = ""
    private var currentNote = ""
    private var currentBadgeText: String?
    private var currentToolTip: () -> String = { "" }
    private var currentAccessibilityLabel: () -> String = { "" }
    private var currentTileAlpha: CGFloat = 1
    private var currentImageAlpha: CGFloat = 1
    private var lastLayoutBounds: NSRect = .zero
    private var lastPixelsPerPoint: CGFloat = 0
    private var lastPictureRequest = 0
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
    private var mark = SwitcherAppPlacementStatus.Mark.none {
        didSet {
            if mark != oldValue {
                noteLabel.content.color = Accent(mark)?.color ?? .secondaryLabelColor
                updateHighlightLayers()
            }
        }
    }
    /// Not while the tile is only drawn in advance.
    var takesPointer = true {
        didSet {
            if takesPointer != oldValue {
                updateTrackingAreas()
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

        selectionLayer.isHidden = true
        accentLayer.isHidden = true
        imageLayer.contentsGravity = .resizeAspect
        layer?.addSublayer(selectionLayer)
        layer?.addSublayer(accentLayer)
        layer?.addSublayer(imageLayer)

        addSubview(nameLabel)
        noteLabel.content.color = .secondaryLabelColor
        addSubview(noteLabel)
        badgeLabel.content.alignment = .right
        badgeLabel.isHidden = true
        addSubview(badgeLabel)
    }

    func configure(_ config: SwitcherIconTileConfiguration) {
        onClick = config.onClick
        onHover = config.onHover
        onMouseMoved = config.onMouseMoved

        isSelected = config.isSelected
        mark = config.mark

        if currentTileAlpha != config.tileAlpha {
            currentTileAlpha = config.tileAlpha
            alphaValue = config.tileAlpha
        }

        var layoutChanged = false
        if currentImageAlpha != config.imageAlpha {
            currentImageAlpha = config.imageAlpha
            layoutChanged = true
        }
        if currentImage !== config.image {
            currentImage = config.image
            layoutChanged = true
        }
        if currentImageSize != config.imageSize {
            currentImageSize = config.imageSize
            layoutChanged = true
        }
        if currentAppearance?.appNameLabelWidth != config.appearance.appNameLabelWidth ||
            currentAppearance?.placementLabelWidth != config.appearance.placementLabelWidth ||
            currentAppearance?.contentSpacing != config.appearance.contentSpacing ||
            currentAppearance?.appNameFont.pointSize != config.appearance.appNameFont.pointSize ||
            currentAppearance?.placementFontSize != config.appearance.placementFontSize ||
            currentAppearance?.hasLabels != config.appearance.hasLabels {
            currentAppearance = config.appearance
            layoutChanged = true
        }

        if currentName != config.name {
            currentName = config.name
            nameLabel.content.text = config.name
            layoutChanged = true
        }

        if currentNote != config.note {
            currentNote = config.note
            noteLabel.content.text = config.note
            layoutChanged = true
        }
        if noteLabel.content.font !== config.noteFont {
            noteLabel.content.font = config.noteFont
            layoutChanged = true
        }

        if currentBadgeText != config.badgeText {
            currentBadgeText = config.badgeText
            if let badgeText = config.badgeText {
                badgeLabel.content.text = badgeText
                badgeLabel.isHidden = false
            } else {
                badgeLabel.isHidden = true
            }
            layoutChanged = true
        }
        if config.badgeText != nil {
            if badgeLabel.content.font !== config.badgeFont {
                badgeLabel.content.font = config.badgeFont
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

    /// A long note continues on a second line.
    private func noteLineCount(width: CGFloat, limit: Int) -> Int {
        guard !currentNote.isEmpty, limit > 0 else {
            return 0
        }
        let isLong = limit > 1 && currentNote.contains(" ") &&
            SwitcherTextPictures.shared.width(of: currentNote, noteLabel.content.font) > width
        noteLabel.content.lineCount = isLong ? 2 : 1
        return noteLabel.content.lineCount
    }

    override func layout() {
        super.layout()
        applyLayoutIfNeeded()
    }

    func applyLayoutIfNeeded() {
        if needsChildLayout || lastLayoutBounds != bounds || lastPixelsPerPoint != pixelsPerPoint {
            layoutContent()
        }
    }

    private var pixelsPerPoint: CGFloat {
        window?.backingScaleFactor ?? 2
    }

    private func layoutContent() {
        guard let appearance = currentAppearance else {
            return
        }
        lastLayoutBounds = bounds
        lastPixelsPerPoint = pixelsPerPoint
        needsChildLayout = false

        let spacing = appearance.contentSpacing
        let nameLineHeight = appearance.lineHeight(appearance.appNameFont)
        let noteWidth = min(bounds.width - 4, appearance.placementLabelWidth)
        let noteHeight = appearance.lineHeight(noteLabel.content.font) *
            CGFloat(noteLineCount(width: noteWidth, limit: appearance.noteLineLimit))
        let textHeight = appearance.textHeight(noteHeight: noteHeight)
        let imageSize = appearance.iconSize(
            wanted: currentImageSize,
            tileHeight: bounds.height,
            textHeight: textHeight
        )
        var y = floor((bounds.height - imageSize - textHeight) / 2)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [selectionLayer, accentLayer] {
            layer.frame = bounds.insetBy(dx: appearance.borderInset, dy: appearance.borderInset)
            layer.cornerRadius = appearance.cornerRadius
        }
        let imageX = floor((bounds.width - imageSize) / 2)
        imageLayer.frame = NSRect(x: imageX, y: y, width: imageSize, height: imageSize)
        imageLayer.opacity = Float(currentImageAlpha)
        showImage()
        CATransaction.commit()
        y += imageSize + spacing

        for label in [nameLabel, noteLabel] where label.isHidden == appearance.hasLabels {
            label.isHidden = !appearance.hasLabels
        }
        let nameWidth = min(bounds.width - 4, appearance.appNameLabelWidth)
        let nameX = floor((bounds.width - nameWidth) / 2)
        let nameFont = appearance.nameFont(for: currentName, width: nameWidth)
        nameLabel.content.font = nameFont
        // All names stand on the same line.
        let lower = appearance.appNameFont.ascender - nameFont.ascender
        place(nameLabel, NSRect(x: nameX, y: y + lower, width: nameWidth, height: nameLineHeight - lower))
        y += nameLineHeight + spacing

        let noteX = floor((bounds.width - noteWidth) / 2)
        place(noteLabel, NSRect(x: noteX, y: y, width: noteWidth, height: noteHeight))

        if !badgeLabel.isHidden {
            let badgeFont = badgeLabel.content.font
            let badgeHeight = ceil(badgeFont.ascender - badgeFont.descender + 2)
            let badgeWidth: CGFloat = 18
            let inset = appearance.borderInset
            let x = bounds.width - badgeWidth - inset - 3
            place(badgeLabel, NSRect(x: x, y: inset + 1, width: badgeWidth, height: badgeHeight))
        }
    }

    /// On whole pixels, rounded the way AppKit does it for a label.
    private func place(_ text: SwitcherText, _ frame: NSRect) {
        text.content.pixelsPerPoint = lastPixelsPerPoint
        text.frame = backingAlignedRect(
            frame,
            options: [.alignMinXNearest, .alignMinYInward, .alignWidthNearest, .alignHeightNearest]
        )
    }

    private func showImage() {
        lastPictureRequest += 1
        let request = lastPictureRequest
        show(currentImage.flatMap { icon in
            (currentAppearance?.isSmall == true ? SwitcherIconPictures.small : .shared).picture(
                of: icon,
                pixels: imageLayer.bounds.width * lastPixelsPerPoint,
                isDark: effectiveAppearance.isDark
            ) { [weak self] picture in
                // The tile may show another app or have another size by now.
                if self?.lastPictureRequest == request {
                    self?.show(picture)
                }
            }
        })
    }

    private func show(_ picture: IOSurface?) {
        guard (imageLayer.contents as AnyObject?) !== picture else {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = picture
        CATransaction.commit()
    }

    var pictures: [IOSurface] {
        ([imageLayer.contents as? IOSurface] + [nameLabel, noteLabel, badgeLabel].map(\.picture)).compactMap { $0 }
    }

    private func layOutAgain() {
        needsChildLayout = true
        needsLayout = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        layOutAgain()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHighlightLayers()
        layOutAgain()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // The preview in the settings is only a picture.
        let area = takesPointer && window is SwitcherPanel ? bounds : .zero
        guard lastTrackingBounds != area else {
            return
        }
        lastTrackingBounds = area
        for trackingArea in trackingAreas {
            removeTrackingArea(trackingArea)
        }
        removeAllToolTips()
        guard !area.isEmpty else {
            return
        }
        addTrackingArea(NSTrackingArea(
            rect: area,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
        addToolTip(area, owner: self, userData: nil)
    }

    override func accessibilityLabel() -> String? {
        currentAccessibilityLabel()
    }

    func view(
        _ view: NSView,
        stringForToolTip tag: NSView.ToolTipTag,
        point: NSPoint,
        userData data: UnsafeMutableRawPointer?
    ) -> String {
        currentToolTip()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, bounds.contains(point) else {
            return nil
        }
        return self
    }

    /// While desktops change, another app can have the focus for a moment.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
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
        badgeLabel.content.color = isSelected ? Self.selectedBadgeColor : Self.badgeColor
    }

    private func updateHighlightLayers() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            applyHighlightColors()
        }
    }

    private func applyHighlightColors() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if isSelected {
            selectionLayer.isHidden = false
            selectionLayer.backgroundColor = NSColor.controlAccentColor
                .withAlphaComponent(mark == .red ? 0.18 : 0.22)
                .cgColor
        } else {
            selectionLayer.isHidden = true
        }

        let accent = Accent(mark)
        accentLayer.isHidden = accent == nil
        if let accent {
            accentLayer.backgroundColor = accent.color
                .withAlphaComponent(isSelected ? accent.selectedFill : accent.fill)
                .cgColor
            accentLayer.borderColor = accent.color.withAlphaComponent(accent.border).cgColor
            accentLayer.borderWidth = accent.borderWidth
        }

        CATransaction.commit()
    }
}
