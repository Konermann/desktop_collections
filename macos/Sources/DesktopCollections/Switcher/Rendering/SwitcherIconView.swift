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
    private let nameLabel = NSTextField(labelWithString: "")
    private let noteLabel = NSTextField(labelWithString: "")
    private let badgeLabel = SwitcherLabelField(labelWithString: "")

    private var currentImage: NSImage?
    private var currentImageSize: CGFloat = 64
    private var currentAppearance: SwitcherRowAppearance?
    private var currentName = ""
    private var currentNote = ""
    private var measuredNote = (text: "", font: NSFont?.none, width: CGFloat(0), lineCount: 0)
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
                noteLabel.textColor = Accent(mark)?.color ?? .secondaryLabelColor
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
        imageLayer.contentsGravity = .resizeAspect
        layer?.addSublayer(selectionLayer)
        layer?.addSublayer(accentLayer)
        layer?.addSublayer(imageLayer)

        nameLabel.textColor = .labelColor
        nameLabel.alignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.maximumNumberOfLines = 1
        nameLabel.translatesAutoresizingMaskIntoConstraints = true
        addSubview(nameLabel)

        noteLabel.textColor = .secondaryLabelColor
        noteLabel.alignment = .center
        noteLabel.cell?.truncatesLastVisibleLine = true
        noteLabel.translatesAutoresizingMaskIntoConstraints = true
        addSubview(noteLabel)

        badgeLabel.alignment = .right
        badgeLabel.translatesAutoresizingMaskIntoConstraints = true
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

        if currentNote != config.note {
            currentNote = config.note
            noteLabel.stringValue = config.note
            layoutChanged = true
        }
        if noteLabel.font !== config.noteFont {
            noteLabel.font = config.noteFont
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

    /// A long note continues on a second line. Measuring takes time, so it happens only once.
    private func noteLineCount(width: CGFloat) -> Int {
        guard !currentNote.isEmpty, let font = noteLabel.font else {
            return 0
        }
        if measuredNote.text != currentNote || measuredNote.font !== font || measuredNote.width != width {
            let labelPadding: CGFloat = 4
            let needed = ceil((currentNote as NSString).size(withAttributes: [.font: font]).width) + labelPadding
            let lineCount = needed > width && currentNote.contains(" ") ? 2 : 1
            noteLabel.maximumNumberOfLines = lineCount
            noteLabel.lineBreakMode = lineCount > 1 ? .byWordWrapping : .byTruncatingTail
            measuredNote = (currentNote, font, width, lineCount)
        }
        return measuredNote.lineCount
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

    /// Less than usual in the settings, where the switcher appears smaller.
    private var pixelsPerPoint: CGFloat {
        guard let window else {
            return 2
        }
        return convert(NSSize(width: 1, height: 1), to: nil).width * window.backingScaleFactor
    }

    private func layoutContent() {
        guard let appearance = currentAppearance else {
            return
        }
        lastLayoutBounds = bounds
        lastPixelsPerPoint = pixelsPerPoint
        needsChildLayout = false

        let spacing = appearance.contentSpacing
        let nameLineHeight = SwitcherRowAppearance.lineHeight(appearance.appNameFont)
        let noteWidth = min(bounds.width - 4, appearance.placementLabelWidth)
        let noteHeight = SwitcherRowAppearance.lineHeight(noteLabel.font ?? appearance.noteFont) *
            CGFloat(noteLineCount(width: noteWidth))
        let textHeight = appearance.textHeight(noteHeight: noteHeight)
        let imageSize = appearance.iconSize(
            wanted: currentImageSize,
            tileHeight: bounds.height,
            textHeight: textHeight
        )
        var y = floor((bounds.height - imageSize - textHeight) / 2)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let highlightFrame = bounds.insetBy(dx: 3, dy: 3)
        selectionLayer.frame = highlightFrame
        accentLayer.frame = highlightFrame
        let imageX = floor((bounds.width - imageSize) / 2)
        imageLayer.frame = NSRect(x: imageX, y: y, width: imageSize, height: imageSize)
        imageLayer.opacity = Float(currentImageAlpha)
        showImage()
        CATransaction.commit()
        y += imageSize + spacing

        let nameWidth = min(bounds.width - 4, appearance.appNameLabelWidth)
        let nameX = floor((bounds.width - nameWidth) / 2)
        nameLabel.frame = NSRect(x: nameX, y: y, width: nameWidth, height: nameLineHeight)
        y += nameLineHeight + spacing

        let noteX = floor((bounds.width - noteWidth) / 2)
        noteLabel.frame = NSRect(x: noteX, y: y, width: noteWidth, height: noteHeight)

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

    private func showImage() {
        lastPictureRequest += 1
        let request = lastPictureRequest
        show(currentImage.flatMap { icon in
            SwitcherIconPictures.shared.picture(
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

    private func show(_ picture: CGImage?) {
        guard (imageLayer.contents as AnyObject?) !== picture else {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = picture
        CATransaction.commit()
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
        guard lastTrackingBounds != bounds, window is SwitcherPanel else {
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
        badgeLabel.textColor = NSColor.secondaryLabelColor.withAlphaComponent(isSelected ? 0.9 : 0.65)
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
