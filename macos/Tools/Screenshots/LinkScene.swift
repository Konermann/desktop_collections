import AppKit

/// Where a clicked link opens. One Firefox has its own window in every collection, and a link stays
/// in the collection in which somebody clicked it.
struct LinkScene {
    static let size = NSSize(width: 690, height: 430)

    var collection: DemoStory.Collection
    /// App that contains the link.
    var sender: String
    var title: String
    var link: String
    /// Tabs of the Firefox window. The first one is the page behind the link.
    var tabs: [String]
    var pageColors: (UInt32, UInt32)

    static let work = LinkScene(
        collection: .work,
        sender: "Outlook",
        title: "Opening day checklist",
        link: "menu.example/draft",
        tabs: ["Menu draft", "Launch board"],
        pageColors: (0x4f7cf7, 0x7a6ff0)
    )
    static let study = LinkScene(
        collection: .study,
        sender: "Preview",
        title: "Lecture 8.pdf",
        link: "campus.example/week-8",
        tabs: ["Memory and learning", "Library"],
        pageColors: (0x0f3f3b, 0x2c9c84)
    )

    private static let ink = NSColor(hex: 0xe9ebf2)
    private static let faint = NSColor(hex: 0x3b404d)

    func image(scale: CGFloat) -> CGImage {
        let canvas = SceneCanvas(size: Self.size, scale: scale)
        let source = NSRect(x: 34, y: 104, width: 246, height: 238)
        let browser = NSRect(x: 322, y: 58, width: 336, height: 316)
        let wallpaper = DesktopScene(display: .laptop, collection: collection, size: Self.size).wallpaper(scale: scale)
        canvas.draw {
            draw(wallpaper, in: canvas.bounds)
            window(browser, title: nil, icon: "Firefox") { drawPage(in: browser) }
            var linkEnd = NSPoint.zero
            window(source, title: title, icon: sender) { linkEnd = drawText(in: source) }
            drawArrow(
                from: NSPoint(x: linkEnd.x + 9, y: linkEnd.y),
                to: NSPoint(x: browser.minX + 10, y: linkEnd.y - 34)
            )
        }
        return canvas.image
    }

    // MARK: - Windows

    private func window(_ frame: NSRect, title: String?, icon: String, content: () -> Void) {
        drawShadow(under: frame, radius: 12, blur: 34, offset: 12, alpha: 0.5)
        withClip(frame, radius: 12) {
            fill(frame, NSColor(hex: 0x1b1d24))
            fill(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 40), NSColor(hex: 0x2b2e37))
            if let title {
                text(title, at: NSPoint(x: frame.minX + 40, y: frame.minY + 11), size: 15, weight: .semibold, color: Self.ink, maxWidth: frame.width - 52)
            }
            content()
        }
        stroke(frame, NSColor.white.withAlphaComponent(0.18), radius: 12)
        if let app = DemoStory.apps.first(where: { $0.name == icon }) {
            draw(SceneIcons.icon(for: app), in: NSRect(x: frame.minX - 24, y: frame.minY - 24, width: 56, height: 56))
        }
    }

    /// Returns the place right after the link.
    private func drawText(in frame: NSRect) -> NSPoint {
        let body = frame.insetBy(dx: 22, dy: 0)
        textLines(in: NSRect(x: body.minX, y: frame.minY + 64, width: body.width, height: 60), widths: [0.96, 0.84, 0.5], height: 8, gap: 13, color: Self.faint)
        let blue = NSColor(hex: 0x7db2ff)
        let width = text(link, at: NSPoint(x: body.minX, y: frame.minY + 136), size: 17, weight: .medium, color: blue, maxWidth: body.width).width
        fill(NSRect(x: body.minX, y: frame.minY + 158, width: width, height: 1.5), blue)
        textLines(in: NSRect(x: body.minX, y: frame.minY + 182, width: body.width, height: 40), widths: [0.9, 0.62], height: 8, gap: 13, color: Self.faint)
        return NSPoint(x: body.minX + width, y: frame.minY + 148)
    }

    private func drawPage(in frame: NSRect) {
        var x = frame.minX + 40
        for (index, tab) in tabs.enumerated() {
            let size = CGFloat(tab.count) * 7.4 + 28
            if index == 0 {
                fill(NSRect(x: x, y: frame.minY + 7, width: size, height: 40), NSColor(hex: 0x1b1d24), radius: 8)
            }
            text(tab, at: NSPoint(x: x + 14, y: frame.minY + 12), size: 14, weight: .medium, color: index == 0 ? Self.ink : NSColor(hex: 0x959db0))
            x += size + 6
        }
        let address = NSRect(x: frame.minX + 18, y: frame.minY + 52, width: frame.width - 36, height: 30)
        fill(address, NSColor(hex: 0x101218), radius: 15)
        text(link, at: NSPoint(x: address.minX + 16, y: address.minY + 6), size: 14, color: Self.ink)

        let hero = NSRect(x: frame.minX + 18, y: address.maxY + 16, width: frame.width - 36, height: 112)
        fill(hero, from: NSColor(hex: pageColors.0), to: NSColor(hex: pageColors.1), radius: 10)
        text(tabs[0], at: NSPoint(x: hero.minX + 20, y: hero.maxY - 46), size: 23, weight: .bold, color: .white)
        textLines(
            in: NSRect(x: hero.minX, y: hero.maxY + 20, width: hero.width, height: 80),
            widths: [0.98, 0.92, 0.6], height: 8, gap: 13, color: Self.faint
        )
    }

    // MARK: - Click

    private func drawArrow(from start: NSPoint, to end: NSPoint) {
        let path = NSBezierPath()
        path.move(to: start)
        path.curve(
            to: end,
            controlPoint1: NSPoint(x: start.x + 44, y: start.y),
            controlPoint2: NSPoint(x: end.x - 44, y: end.y)
        )
        path.move(to: NSPoint(x: end.x - 13, y: end.y - 11))
        path.line(to: end)
        path.line(to: NSPoint(x: end.x - 13, y: end.y + 11))
        path.lineWidth = 5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.6)
        shadow.shadowBlurRadius = 10
        shadow.set()
        NSColor.white.setStroke()
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
}
