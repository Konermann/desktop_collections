import AppKit

/// The look of what is inside the bubbles.
struct BubbleStyle {
    static let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let noteFont = NSFont.systemFont(ofSize: 10.5)
    static let nameFont = NSFont.systemFont(ofSize: 10.5)
    static let labelFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)
    static let titleHeight = 18.0
    static let noteHeight = 14.0
    /// Between the name of a bubble and its apps.
    private static let titleGap = 7.0
    private static let longestTitle = 170.0
    static let dotSize = 7.0
    static let dotGap = 5.0

    let isDark: Bool
    let pixelsPerPoint: CGFloat
    let text: CGColor
    let note: CGColor
    let button: CGColor
    let pointedButton: CGColor
    let accent: CGColor
    let focusRing: CGColor

    init(for view: NSView) {
        let appearance = view.effectiveAppearance
        isDark = appearance.isDark
        pixelsPerPoint = view.window?.backingScaleFactor ?? 2
        func resolved(_ color: NSColor, alpha: Double? = nil) -> CGColor {
            var resolved = color.cgColor
            appearance.performAsCurrentDrawingAppearance { resolved = color.cgColor }
            return alpha.flatMap { resolved.copy(alpha: $0) } ?? resolved
        }
        text = resolved(.labelColor)
        note = resolved(.secondaryLabelColor)
        button = resolved(.labelColor, alpha: isDark ? 0.13 : 0.08)
        pointedButton = resolved(.labelColor, alpha: isDark ? 0.24 : 0.16)
        accent = resolved(.controlAccentColor)
        focusRing = resolved(.keyboardFocusIndicatorColor)
    }

    /// How visible the inside and the outline of a bubble are.
    func strength(emphasis: Double) -> (inside: Float, rim: Float) {
        isDark
            ? (Float(0.20 + 0.13 * emphasis), Float(0.18 + 0.26 * emphasis))
            : (Float(0.15 + 0.12 * emphasis), Float(0.16 + 0.28 * emphasis))
    }

    static func width(of text: String, _ font: NSFont) -> Double {
        (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }

    /// Without the company if there is not enough space, so that "Microsoft Word" does not become "Microsoft...".
    static func shortName(of app: String, width space: Double) -> String {
        let words = app.split(separator: " ", maxSplits: 1)
        return words.count == 2 && companies.contains(words[0]) && width(of: app, nameFont) > space ? String(words[1]) : app
    }

    private static let companies: Set<Substring> = ["Adobe", "Google", "JetBrains", "LibreOffice", "Microsoft"]

    static func nameWidth(of bubble: BubbleContent.Bubble) -> Double {
        min(width(of: bubble.name, titleFont) + 2, longestTitle)
    }

    /// The name with its dot, and some space before the apps.
    static func title(of bubble: BubbleContent.Bubble) -> BubbleTitle {
        let name = nameWidth(of: bubble) + (bubble.isVisible ? 2 * (dotSize + dotGap) : 0)
        return BubbleTitle(
            name: CGSize(width: name, height: titleHeight + titleGap),
            note: bubble.note.map { CGSize(width: width(of: $0, noteFont) + 2, height: noteHeight) } ?? .zero
        )
    }
}

extension CATextLayer {
    convenience init(_ font: NSFont) {
        self.init()
        self.font = font
        fontSize = font.pointSize
        alignmentMode = .center
        truncationMode = .end
    }

    func set(_ text: String, _ color: CGColor, _ style: BubbleStyle) {
        string = text
        foregroundColor = color
        contentsScale = style.pixelsPerPoint
    }
}
