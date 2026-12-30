import AppKit
import IOSurface

/// A short text in the switcher that looks like a label of AppKit, but is only drawn once.
///
/// A large switcher shows 150 of them, and most change with every collection and every search letter. Drawing them each
/// time took longer than everything else together.
class SwitcherText: NSView {
    struct Content: Hashable {
        var text = ""
        /// Takes the place of the text, and has colors of its own.
        var title: SwitcherRowTitle?
        var font = NSFont.systemFont(ofSize: 11)
        var color = NSColor.labelColor
        var alignment = NSTextAlignment.center
        var lineCount = 1
        var pixelsPerPoint: CGFloat = 2
    }

    var content = Content() {
        didSet {
            if content != oldValue {
                needsDisplay = true
            }
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.contentsGravity = .topLeft
        translatesAutoresizingMaskIntoConstraints = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override var isFlipped: Bool {
        true
    }

    override var allowsVibrancy: Bool {
        SwitcherTextPictures.shared.isVibrant(content.color, in: effectiveAppearance)
    }

    override var wantsUpdateLayer: Bool {
        true
    }

    override func setFrameSize(_ newSize: NSSize) {
        if newSize != frame.size {
            needsDisplay = true
        }
        super.setFrameSize(newSize)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// For example on another display.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let window {
            content.pixelsPerPoint = window.backingScaleFactor
        }
    }

    override func updateLayer() {
        layer?.contentsScale = content.pixelsPerPoint
        layer?.contents = SwitcherTextPictures.shared.picture(of: content, size: pictureSize, appearance: effectiveAppearance)
    }

    /// How much of the view there is to draw.
    var pictureSize: NSSize {
        bounds.size
    }

    var picture: IOSurface? {
        layer?.contents as? IOSurface
    }
}

/// The texts of the switcher as pictures. Only for the main thread.
final class SwitcherTextPictures {
    static let shared = SwitcherTextPictures()

    private struct Text: Hashable {
        let content: SwitcherText.Content
        let pixelsWide: Int
        let pixelsHigh: Int
        let appearance: NSAppearance.Name
    }

    private struct Measured: Hashable {
        var text = ""
        var title: SwitcherRowTitle?
        let font: NSFont
    }

    private struct ColorUse: Hashable {
        let color: NSColor
        let appearance: NSAppearance.Name
    }

    private let pictures: PictureCache<Text>
    private var widths: [Measured: CGFloat] = [:]
    private var vibrantColors: [ColorUse: Bool] = [:]
    /// Draws all of them, so that they look like any other label.
    private let label = NSTextField(labelWithString: "")
    /// How much wider than its text a centered label has to be, or it cuts the text. Only macOS knows.
    private lazy var labelPadding: CGFloat = {
        label.alignment = .center
        label.stringValue = "M"
        let text = label.attributedStringValue.size().width
        return ceil((label.cell?.cellSize.width ?? text + 8) - text)
    }()

    init(memoryLimit: Int = 16 << 20) {
        pictures = PictureCache(limit: memoryLimit)
        label.cell?.truncatesLastVisibleLine = true
        // The search has the accent color.
        NotificationCenter.default.addObserver(
            self, selector: #selector(clear), name: NSColor.systemColorsDidChangeNotification, object: nil
        )
    }

    @objc private func clear() {
        pictures.removeAll()
    }

    /// AppKit mixes some colors of a label with whatever is behind the panel, for example gray.
    func isVibrant(_ color: NSColor, in appearance: NSAppearance) -> Bool {
        let use = ColorUse(color: color, appearance: appearance.name)
        if let isVibrant = vibrantColors[use] {
            return isVibrant
        }
        label.appearance = appearance
        label.textColor = color
        vibrantColors[use] = label.allowsVibrancy
        return label.allowsVibrancy
    }

    /// How much room a text needs in one line.
    func width(of text: String, _ font: NSFont) -> CGFloat {
        width(of: Measured(text: text, font: font))
    }

    func width(of title: SwitcherRowTitle, _ font: NSFont) -> CGFloat {
        width(of: Measured(title: title, font: font))
    }

    private func width(of measured: Measured) -> CGFloat {
        if let width = widths[measured] {
            return width
        }
        if widths.count >= 1_000 {
            widths.removeAll()
        }
        let text = measured.title?.text(font: measured.font) ??
            NSAttributedString(string: measured.text, attributes: [.font: measured.font])
        let width = ceil(text.size().width) + labelPadding
        widths[measured] = width
        return width
    }

    func picture(of content: SwitcherText.Content, size: NSSize, appearance: NSAppearance) -> IOSurface? {
        let text = Text(
            content: content,
            pixelsWide: Int((size.width * content.pixelsPerPoint).rounded()),
            pixelsHigh: Int((size.height * content.pixelsPerPoint).rounded()),
            appearance: appearance.name
        )
        guard !content.text.isEmpty || content.title != nil, text.pixelsWide > 0, text.pixelsHigh > 0 else {
            return nil
        }
        if let picture = pictures[text] {
            return picture
        }
        let picture = draw(text, appearance)
        pictures[text] = picture
        return picture
    }

    func rest(except shown: Set<ObjectIdentifier>) {
        pictures.rest(except: shown)
    }

    private func draw(_ text: Text, _ appearance: NSAppearance) -> IOSurface? {
        let content = text.content
        let scale = content.pixelsPerPoint
        label.appearance = appearance
        if let title = content.title {
            label.attributedStringValue = title.text(font: content.font)
        } else {
            label.stringValue = content.text
            label.font = content.font
            label.textColor = content.color
        }
        label.alignment = content.alignment
        label.maximumNumberOfLines = content.lineCount
        label.lineBreakMode = content.lineCount > 1 ? .byWordWrapping : .byTruncatingTail
        label.frame = NSRect(x: 0, y: 0, width: CGFloat(text.pixelsWide) / scale, height: CGFloat(text.pixelsHigh) / scale)
        return SharedPicture.draw(pixelsWide: text.pixelsWide, pixelsHigh: text.pixelsHigh) { context in
            context.translateBy(x: 0, y: CGFloat(text.pixelsHigh))
            context.scaleBy(x: scale, y: -scale)
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            appearance.performAsCurrentDrawingAppearance {
                label.cell?.draw(withFrame: label.bounds, in: label)
            }
        }
    }
}
