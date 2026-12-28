import AppKit

/// A short text in the switcher that looks like a label of AppKit, but is only drawn once.
///
/// A large switcher shows 150 of them, and most change with every collection and every search letter. Drawing them each
/// time took longer than everything else together.
final class SwitcherText: NSView {
    struct Content: Hashable {
        var text = ""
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

    override func updateLayer() {
        layer?.contentsScale = content.pixelsPerPoint
        layer?.contents = SwitcherTextPictures.shared.picture(of: content, size: bounds.size, appearance: effectiveAppearance)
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
        let text: String
        let font: NSFont
    }

    private struct ColorUse: Hashable {
        let color: NSColor
        let appearance: NSAppearance.Name
    }

    private final class Key: NSObject {
        let text: Text

        init(_ text: Text) {
            self.text = text
        }

        override var hash: Int {
            text.hashValue
        }

        override func isEqual(_ object: Any?) -> Bool {
            (object as? Key)?.text == text
        }
    }

    private let pictures = NSCache<Key, CGImage>()
    private var widths: [Measured: CGFloat] = [:]
    private var vibrantColors: [ColorUse: Bool] = [:]
    /// Draws all of them, so that they look like any other label.
    private let label = NSTextField(labelWithString: "")

    init(memoryLimit: Int = 16 << 20) {
        pictures.totalCostLimit = memoryLimit
        label.cell?.truncatesLastVisibleLine = true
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
        let measured = Measured(text: text, font: font)
        if let width = widths[measured] {
            return width
        }
        if widths.count >= 1_000 {
            widths.removeAll()
        }
        let labelPadding: CGFloat = 4
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width) + labelPadding
        widths[measured] = width
        return width
    }

    func picture(of content: SwitcherText.Content, size: NSSize, appearance: NSAppearance) -> CGImage? {
        let text = Text(
            content: content,
            pixelsWide: Int((size.width * content.pixelsPerPoint).rounded()),
            pixelsHigh: Int((size.height * content.pixelsPerPoint).rounded()),
            appearance: appearance.name
        )
        guard !content.text.isEmpty, text.pixelsWide > 0, text.pixelsHigh > 0 else {
            return nil
        }
        let key = Key(text)
        if let picture = pictures.object(forKey: key) {
            return picture
        }
        guard let picture = draw(text, appearance) else {
            return nil
        }
        pictures.setObject(picture, forKey: key, cost: picture.bytesPerRow * picture.height)
        return picture
    }

    private func draw(_ text: Text, _ appearance: NSAppearance) -> CGImage? {
        let content = text.content
        let scale = content.pixelsPerPoint
        guard let colors = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(
                  data: nil,
                  width: text.pixelsWide,
                  height: text.pixelsHigh,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colors,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else {
            return nil
        }
        context.translateBy(x: 0, y: CGFloat(text.pixelsHigh))
        context.scaleBy(x: scale, y: -scale)
        label.appearance = appearance
        label.stringValue = content.text
        label.font = content.font
        label.textColor = content.color
        label.alignment = content.alignment
        label.maximumNumberOfLines = content.lineCount
        label.lineBreakMode = content.lineCount > 1 ? .byWordWrapping : .byTruncatingTail
        label.frame = NSRect(x: 0, y: 0, width: CGFloat(text.pixelsWide) / scale, height: CGFloat(text.pixelsHigh) / scale)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        appearance.performAsCurrentDrawingAppearance {
            label.cell?.draw(withFrame: label.bounds, in: label)
        }
        return context.makeImage()
    }
}
