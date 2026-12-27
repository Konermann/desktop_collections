import AppKit

/// The running apps without a place, in a box beside or below the apps of the current collection. A click on its
/// title leads to the page where the user sorts them.
final class SwitcherUnsortedGroupView: NSView {
    /// The bubble in the settings has the same name.
    static let title = "Not sorted yet"
    /// The box is a bit higher than its content, so that nothing touches its border.
    private static let outset: CGFloat = 4

    let iconFlow = SwitcherIconFlowView()
    private let titleLabel = SwitcherLabelField(labelWithString: "")
    private var titleFont: NSFont?
    private var titleTop: CGFloat = 0
    private var iconsTop: CGFloat = 0
    private var padding: CGFloat = 0

    var onTitleClick: (() -> Void)? {
        didSet { titleLabel.onClick = onTitleClick }
    }

    override var isFlipped: Bool {
        true
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = true
        wantsLayer = true
        layer?.cornerRadius = SwitcherRenderer.panelCornerRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        titleLabel.alignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = true
        titleLabel.toolTip = "Open, but in no collection. Click to sort them."
        addSubview(iconFlow)
        addSubview(titleLabel)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
        layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.1).cgColor
    }

    /// - Parameter appearance: The one of the row, because both titles are on the same line.
    func prepare(appearance: SwitcherRowAppearance, padding: CGFloat) {
        self.padding = padding
        iconFlow.grid = appearance.grid
        iconsTop = appearance.titleHeight + SwitcherRowContainerView.titleToFlowSpacing + Self.outset
        let font = NSFont.systemFont(ofSize: appearance.titleFont.pointSize * 0.8, weight: .medium)
        titleTop = appearance.titleFont.ascender - font.ascender + Self.outset
        guard font != titleFont else {
            return
        }
        titleFont = font
        let title = NSMutableAttributedString(
            string: Self.title,
            attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
        )
        title.append(NSAttributedString(
            string: " ›",
            attributes: [.font: font, .foregroundColor: NSColor.tertiaryLabelColor]
        ))
        titleLabel.attributedStringValue = SwitcherRenderer.centered(title)
    }

    /// - Parameter content: Where the title and the icons belong, without the border.
    func place(in content: NSRect) {
        let box = content.insetBy(dx: 0, dy: -Self.outset).integral
        if frame != box {
            frame = box
        }
        layoutContent()
    }

    override func layout() {
        super.layout()
        layoutContent()
    }

    private func layoutContent() {
        let title = NSRect(x: 0, y: titleTop, width: bounds.width, height: iconsTop - titleTop)
        if titleLabel.frame != title {
            titleLabel.frame = title
        }
        let icons = NSRect(
            x: padding,
            y: iconsTop,
            width: bounds.width - 2 * padding,
            height: bounds.height - iconsTop - Self.outset
        )
        if iconFlow.frame != icons {
            iconFlow.frame = icons
        }
        iconFlow.layoutTiles()
    }
}
