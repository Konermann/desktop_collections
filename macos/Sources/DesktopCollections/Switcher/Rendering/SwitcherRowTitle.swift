import AppKit

/// The title above the apps of a row, for example a badge with the number 1 and *Work*. Beside the current one are its
/// desktops and what the user types.
struct SwitcherRowTitle: Hashable {
    enum End: Hashable {
        case none
        /// A click on the title opens the settings.
        case arrow
        case search(String)
    }

    /// Only for collections, starting with 1.
    var number: Int?
    var name: String
    var desktops = ""
    var end = End.none

    /// For VoiceOver, which cannot read the badge.
    var words: String {
        var words = [name]
        if let number {
            words.append("collection \(number)")
        }
        if !desktops.isEmpty {
            words.append(desktops)
        }
        if case .search(let query) = end {
            words.append("Search: \(query)")
        }
        return words.joined(separator: ", ")
    }

    func text(font: NSFont) -> NSAttributedString {
        let text = NSMutableAttributedString()
        func add(_ words: String, _ color: NSColor, _ font: NSFont = font) {
            text.append(NSAttributedString(string: words, attributes: [.font: font, .foregroundColor: color]))
        }
        if let number {
            text.append(NSAttributedString(attachment: Self.badge(number, beside: font)))
            add("  ", .labelColor)
            // Without a font, a badge makes the line as high as the default one needs.
            text.addAttribute(.font, value: font, range: NSRange(location: 0, length: 1))
        }
        add(name, .labelColor)
        if !desktops.isEmpty {
            let small = NSFont.systemFont(ofSize: max(Self.smallestFont, font.pointSize * 0.72), weight: .medium)
            add("   \(desktops)", .secondaryLabelColor, small)
        }
        switch end {
        case .none: break
        case .arrow: add(" ›", .tertiaryLabelColor)
        case .search(let query): add("  Search: \(query)", .controlAccentColor)
        }
        text.addAttribute(.paragraphStyle, value: Self.centered, range: NSRange(location: 0, length: text.length))
        return text
    }

    /// A label only knows where to put a text without attributes.
    private static let centered: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    /// Nobody can read smaller texts.
    private static let smallestFont: CGFloat = 9

    /// Gray, because colors already say where a window is.
    private static func badge(_ number: Int, beside font: NSFont) -> NSTextAttachment {
        let height = (font.pointSize * 1.22).rounded()
        let digits = NSFont.monospacedDigitSystemFont(ofSize: max(smallestFont, font.pointSize * 0.8), weight: .semibold)
        let digitsWidth = ("\(number)" as NSString).size(withAttributes: [.font: digits]).width
        let size = NSSize(width: max(height, ceil(digitsWidth + height * 0.45)), height: height)
        let badge = NSTextAttachment()
        badge.image = NSImage(size: size, flipped: false) { area in
            NSColor.labelColor.withAlphaComponent(0.1).setFill()
            NSBezierPath(roundedRect: area, xRadius: height * 0.28, yRadius: height * 0.28).fill()
            let text = NSAttributedString(string: "\(number)", attributes: [.font: digits, .foregroundColor: NSColor.labelColor])
            // The middle of a digit is half as high as a capital letter.
            let baseline = (height - digits.capHeight) / 2
            text.draw(at: NSPoint(x: (size.width - digitsWidth) / 2, y: baseline + digits.descender))
            return true
        }
        badge.bounds = NSRect(origin: NSPoint(x: 0, y: ((font.capHeight - height) / 2).rounded()), size: size)
        return badge
    }
}

/// The title of a row, in the middle of a line that is as wide as the panel.
final class SwitcherRowTitleView: SwitcherText {
    var onClick: (() -> Void)?
    /// Whether the empty parts of the line take clicks as well.
    var takesClicksBeside = true

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        layer?.contentsGravity = .top
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    /// The empty part on each side. Whole points keep the letters sharp.
    private var margin: CGFloat {
        guard let title = content.title else {
            return 0
        }
        return max(0, floor((bounds.width - SwitcherTextPictures.shared.width(of: title, content.font)) / 2))
    }

    /// A picture of the whole line would need several times the memory.
    override var pictureSize: NSSize {
        NSSize(width: bounds.width - margin * 2, height: bounds.height)
    }

    // MARK: Clicks

    func takesClick(at point: NSPoint) -> Bool {
        onClick != nil && (takesClicksBeside || bounds.insetBy(dx: max(0, margin - 4), dy: 0).contains(point))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    // MARK: VoiceOver

    override func accessibilityValue() -> Any? {
        content.title?.words
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return onClick != nil
    }
}
