import AppKit

/// The icon and the name of an app.
final class BubbleAppLayer: CALayer {
    private let image = CALayer()
    private let title = CATextLayer(BubbleStyle.nameFont)
    private var icon: NSImage?
    private var pixels: CGFloat = 0
    private var isDark = false

    override init() {
        super.init()
        image.contentsGravity = .resizeAspect
        image.minificationFilter = .trilinear
        addSublayer(image)
        addSublayer(title)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ app: SettingsApp, _ scale: BubbleLayout.Scale, _ style: BubbleStyle) {
        title.set(BubbleStyle.shortName(of: app.name, width: scale.cell.width - 4), style.text, style)
        let icon = app.icon()
        // The icon under the pointer gets a bit larger.
        let pixels = scale.icon * 1.15 * style.pixelsPerPoint
        guard icon !== self.icon || pixels != self.pixels || style.isDark != isDark else {
            return
        }
        (self.icon, self.pixels, isDark) = (icon, pixels, style.isDark)
        image.contents = SwitcherIconPictures.shared.picture(of: icon, pixels: pixels, isDark: isDark) { [weak self] picture in
            if let self, self.icon === icon, self.pixels == pixels {
                image.contents = picture
            }
        }
    }

    /// - Parameter growth: How much larger the icon is than usual, 0.1 for a tenth.
    func place(_ pose: BubblePose, width: Double, growth: Double, showsName: Bool) {
        let frame = BubbleScene.iconFrame(pose)
        opacity = Float(pose.opacity)
        image.frame = frame.insetBy(dx: -frame.width * growth / 2, dy: -frame.height * growth / 2)
        title.opacity = showsName ? Float(pose.names) : 0
        title.frame = CGRect(x: pose.center.x - width / 2 + 2, y: frame.maxY + 2, width: width - 4, height: 14)
    }
}

/// The button that adds an app.
final class BubbleAddLayer: CALayer {
    private let plus = CAShapeLayer()
    private var drawnSize = 0.0

    override init() {
        super.init()
        plus.lineWidth = 1.5
        plus.lineCap = .round
        addSublayer(plus)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func place(_ pose: BubblePose, isPointedAt: Bool, _ style: BubbleStyle) {
        opacity = Float(pose.opacity)
        frame = BubbleScene.iconFrame(pose)
        backgroundColor = isPointedAt ? style.pointedButton : style.button
        plus.strokeColor = isPointedAt ? style.text : style.note
        guard pose.size != drawnSize else {
            return
        }
        drawnSize = pose.size
        cornerRadius = pose.size / 2
        let middle = CGPoint(x: bounds.midX, y: bounds.midY), length = pose.size * 0.17
        let path = CGMutablePath()
        path.move(to: middle.moved(x: -length))
        path.addLine(to: middle.moved(x: length))
        path.move(to: middle.moved(y: -length))
        path.addLine(to: middle.moved(y: length))
        plus.path = path
    }
}

/// The name of a bubble, a note below it, and the dots that open its menu.
final class BubbleTitleLayer: CALayer {
    private let title = CATextLayer(BubbleStyle.titleFont)
    private let note = CATextLayer(BubbleStyle.noteFont)
    private let here = CALayer()
    private let dots = CAShapeLayer()

    override init() {
        super.init()
        here.cornerRadius = BubbleStyle.dotSize / 2
        for layer in [title, note, here, dots] {
            addSublayer(layer)
        }
        let path = CGMutablePath()
        for x in [0.0, 5.5, 11.0] {
            path.addEllipse(in: CGRect(x: x, y: 0, width: 3, height: 3))
        }
        dots.path = path
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ bubble: BubbleContent.Bubble, _ style: BubbleStyle) {
        let size = BubbleStyle.title(of: bubble).size(notes: 1), nameWidth = BubbleStyle.nameWidth(of: bubble)
        bounds = CGRect(origin: .zero, size: size)
        title.set(bubble.name, style.text, style)
        title.frame = CGRect(x: (size.width - nameWidth) / 2, y: 0, width: nameWidth, height: BubbleStyle.titleHeight)
        note.set(bubble.note ?? "", style.note, style)
        note.frame = CGRect(x: 0, y: BubbleStyle.titleHeight, width: size.width, height: BubbleStyle.noteHeight)
        here.isHidden = !bubble.isVisible
        here.backgroundColor = style.accent
        here.frame = CGRect(
            x: title.frame.minX - BubbleStyle.dotGap - BubbleStyle.dotSize,
            y: (BubbleStyle.titleHeight - BubbleStyle.dotSize) / 2,
            width: BubbleStyle.dotSize,
            height: BubbleStyle.dotSize
        )
        dots.frame = CGRect(x: size.width + 8, y: BubbleStyle.titleHeight / 2 - 1.5, width: 14, height: 3)
        dots.fillColor = style.note
    }

    func place(_ pose: BubblePose, showsName: Bool, showsDots: Bool) {
        // Without its note, the name moves down to the middle.
        let missing = note.string as? String == "" ? 0 : BubbleStyle.noteHeight * (1 - pose.names)
        position = pose.center.moved(y: missing / 2)
        opacity = Float(pose.opacity)
        note.opacity = Float(pose.names)
        title.isHidden = !showsName
        dots.isHidden = !showsDots
    }
}

/// Says next to the pointer what happens when somebody lets go.
final class BubbleDragLabel: CALayer {
    private let text = CATextLayer(BubbleStyle.labelFont)
    private var shown = ""
    private var textWidth = 0.0

    override init() {
        super.init()
        cornerRadius = 10
        addSublayer(text)
        isHidden = true
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ label: String?, below icon: CGRect, inside area: CGRect, _ style: BubbleStyle) {
        isHidden = label == nil
        guard let label else {
            return
        }
        if label != shown || text.contentsScale != style.pixelsPerPoint {
            shown = label
            textWidth = BubbleStyle.width(of: label, BubbleStyle.labelFont)
            text.set(label, .white, style)
        }
        let width = min(textWidth + 18, area.width)
        backgroundColor = style.accent
        text.frame = CGRect(x: 8, y: 2.5, width: width - 16, height: 16)
        let x = min(max(icon.midX - width / 2, area.minX), area.maxX - width)
        frame = CGRect(x: x, y: min(icon.maxY + 5, area.maxY - 20), width: width, height: 20)
    }
}
