import AppKit

/// Every image the README uses. Each function returns a finished bitmap.
final class Screenshots {
    /// Logical size of the drawn laptop display.
    static let screen = NSSize(width: 1512, height: 945)

    private let switcher: DemoSwitcher
    private var desktops: [DemoStory.Collection: CGImage] = [:]
    private var blurredDesktops: [DemoStory.Collection: CGImage] = [:]
    private let desktopScale: CGFloat = 2

    init() throws {
        switcher = try DemoSwitcher(visibleFrame: DesktopScene.visibleFrame(for: Self.screen))
    }

    // MARK: - Stills

    /// The switcher over the Work desktop.
    func hero() -> CGImage {
        switcher.select(.work, app: "Google Chrome")
        return screenImage(collection: .work, scale: 2)
    }

    /// The panel only, on plain wallpaper.
    func panel(collection: DemoStory.Collection, app: String? = nil, search: String = "") -> CGImage {
        switcher.select(collection, app: app, search: search)
        let frame = panelFrame().insetBy(dx: -34, dy: -34)
        return Self.composite(
            desktop: DesktopScene(display: .laptop, collection: collection, size: Self.screen).wallpaper(scale: 2),
            blurred: nil,
            switcher: switcher,
            size: Self.screen,
            scale: 2
        ).cropping(to: frame.scaled(by: 2))!
    }

    /// One tile, large enough to explain its color.
    func tile(app: String, in row: DemoStory.Collection?) -> CGImage {
        let scale: CGFloat = row == nil ? 5 : 3.2
        switcher.select(.work, app: "Google Chrome")
        guard let tile = switcher.tileFrame(app: app, in: row) else {
            fatalError("\(app) is not visible in this row.")
        }
        // Wide enough to show the panel around the tile, but none of its neighbors. Small tiles are close together.
        let margin = row == nil ? 5 : tile.height * 0.1
        let panel = panelFrame()
        let frame = tile.offsetBy(dx: panel.minX, dy: panel.minY).insetBy(dx: -margin, dy: -margin)
        let image = screenImage(collection: .work, scale: scale).cropping(to: frame.scaled(by: scale))!
        let canvas = SceneCanvas(size: NSSize(width: 240 * frame.width / frame.height, height: 240), scale: 2)
        canvas.draw {
            withClip(canvas.bounds, radius: 26) { draw(image, in: canvas.bounds) }
        }
        return canvas.image
    }

    /// Both displays before and after choosing another collection.
    func displays() throws -> CGImage {
        let canvas = SceneCanvas(size: NSSize(width: 1500, height: 610), scale: 2)
        let monitor = NSSize(width: 1680, height: 945)
        let monitorSwitcher = try DemoSwitcher(visibleFrame: DesktopScene.visibleFrame(for: monitor))
        monitorSwitcher.select(.study, app: "Word")
        let choosing = Self.composite(
            desktop: DesktopScene(display: .monitor, collection: .work, size: monitor).image(scale: 1),
            blurred: nil,
            switcher: monitorSwitcher,
            size: monitor,
            scale: 1
        )
        let chosen = DesktopScene(display: .monitor, collection: .study, size: monitor, chosenApp: "Word").image(scale: 1)
        canvas.draw {
            fill(canvas.bounds, from: NSColor(hex: 0x141a2b), to: NSColor(hex: 0x222a44))
            drawDesk(monitor: choosing, laptop: desktop(.work), title: "Choose Study on one display", in: NSRect(x: 40, y: 34, width: 680, height: 560))
            drawDesk(monitor: chosen, laptop: desktop(.study), title: "Both displays switch", in: NSRect(x: 780, y: 34, width: 680, height: 560))
            symbol("arrow.right.circle.fill", center: NSPoint(x: 750, y: 236), size: 46, weight: .semibold, color: NSColor(hex: 0x4d8dff), badge: .white)
        }
        return canvas.image
    }

    /// The same Firefox in two collections, each with the link that was clicked there.
    func links() -> CGImage {
        let canvas = SceneCanvas(size: NSSize(width: 1500, height: 580), scale: 2)
        canvas.draw {
            fill(canvas.bounds, from: NSColor(hex: 0x141a2b), to: NSColor(hex: 0x222a44))
            for (index, scene) in [LinkScene.work, .study].enumerated() {
                let frame = NSRect(origin: NSPoint(x: 40 + CGFloat(index) * 730, y: 40), size: LinkScene.size)
                drawShadow(under: frame, radius: 18, blur: 30, offset: 10, alpha: 0.5)
                withClip(frame, radius: 18) { draw(scene.image(scale: 2), in: frame) }
                stroke(frame, NSColor.white.withAlphaComponent(0.2), radius: 18)
                let name = scene.collection.title
                text("Clicked in \(name), opens in \(name)", at: NSPoint(x: frame.midX, y: frame.maxY + 34), size: 27, weight: .semibold, color: .white, alignment: .center)
            }
        }
        return canvas.image
    }

    /// What chats and other websites show next to a link to the repository. The name has to be readable on a small card.
    func socialPreview() -> CGImage {
        let canvas = SceneCanvas(size: NSSize(width: 1280, height: 640), scale: 1)
        switcher.select(.work, app: "Google Chrome")
        let panel = panelFrame()
        let picture = screenImage(collection: .work, scale: 2).cropping(to: panel.scaled(by: 2))!
        // The lower edge cuts the last row, so that the others get larger.
        let frame = NSRect(x: 50, y: 184, width: 1180, height: 1180 * panel.height / panel.width)
        let radius = SwitcherRenderer.panelCornerRadius * frame.width / panel.width
        let icon = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../shared/assets/icon.svg")
        canvas.draw {
            draw(DesktopScene(display: .laptop, collection: .work, size: canvas.size).wallpaper(scale: 1), in: canvas.bounds)
            fill(canvas.bounds, NSColor.black.withAlphaComponent(0.34))
            if let icon = NSImage(contentsOf: icon) {
                // The icon has a margin of its own.
                draw(icon, in: NSRect(x: 43, y: 34, width: 120, height: 120))
            }
            text("Desktop Collections", at: NSPoint(x: 192, y: 32), size: 62, weight: .bold, color: .white)
            text("The app switcher that knows what you are working on", at: NSPoint(x: 195, y: 108), size: 31, weight: .medium, color: NSColor.white.withAlphaComponent(0.86))
            drawShadow(under: frame, radius: radius, blur: 34, offset: 8, alpha: 0.5)
            withClip(frame, radius: radius) { draw(picture, in: frame) }
            stroke(frame, NSColor.white.withAlphaComponent(0.2), radius: radius)
        }
        return canvas.image
    }

    // MARK: - Animation

    struct Frame {
        var image: CGImage
        var milliseconds: Int
    }

    /// Robin opens the switcher, looks around, types and lands on the Study desktop.
    func demoFrames() -> [Frame] {
        var frames: [Frame] = []
        func show(_ collection: DemoStory.Collection?, app: String? = nil, search: String = "", keys: [String], _ milliseconds: Int) {
            switcher.select(collection, app: app, search: search)
            frames.append(Frame(image: screenImage(collection: .work, scale: 1, keys: keys), milliseconds: milliseconds))
        }
        frames.append(Frame(image: plain(.work, scale: 1), milliseconds: 900))
        show(.work, app: "Google Chrome", keys: ["⌥ option", "⇥ tab"], 1_900)
        show(.work, app: "VS Code", keys: ["⇥ tab"], 800)
        show(.work, app: "WhatsApp", keys: ["7"], 900)
        show(nil, keys: ["⌘ command"], 1_500)
        show(.work, keys: ["⌥ option"], 700)
        show(.study, keys: ["↓"], 1_300)
        show(.personal, keys: ["↓"], 1_100)
        show(.work, keys: ["↓"], 600)
        show(.work, search: "f", keys: ["F"], 300)
        show(.work, search: "fi", keys: ["I"], 300)
        show(.work, search: "fir", keys: ["R"], 1_500)
        show(.work, search: "fir", keys: ["↩ return"], 600)
        let steps = 9
        for step in 1..<steps {
            let progress = CGFloat(step) / CGFloat(steps)
            let eased = progress * progress * (3 - 2 * progress)
            frames.append(Frame(image: slide(from: .work, to: .study, progress: eased), milliseconds: 40))
        }
        frames.append(Frame(image: plain(.study, scale: 1), milliseconds: 2_200))
        return frames
    }

    // MARK: - Composition

    private func desktop(_ collection: DemoStory.Collection) -> CGImage {
        if let cached = desktops[collection] {
            return cached
        }
        // The animation reaches the Study desktop by choosing Firefox.
        let chosenApp = collection == .study ? "Firefox" : nil
        let image = DesktopScene(display: .laptop, collection: collection, size: Self.screen, chosenApp: chosenApp)
            .image(scale: desktopScale)
        desktops[collection] = image
        return image
    }

    private func plain(_ collection: DemoStory.Collection, scale: CGFloat) -> CGImage {
        let canvas = SceneCanvas(size: Self.screen, scale: scale)
        canvas.draw { draw(desktop(collection), in: canvas.bounds) }
        return canvas.image
    }

    private func slide(from old: DemoStory.Collection, to new: DemoStory.Collection, progress: CGFloat) -> CGImage {
        let canvas = SceneCanvas(size: Self.screen, scale: 1)
        canvas.draw {
            draw(desktop(old), in: canvas.bounds.offsetBy(dx: -Self.screen.width * progress, dy: 0))
            draw(desktop(new), in: canvas.bounds.offsetBy(dx: Self.screen.width * (1 - progress), dy: 0))
        }
        return canvas.image
    }

    private func panelFrame() -> NSRect {
        Self.panelFrame(for: switcher, in: Self.screen)
    }

    private static func panelFrame(for switcher: DemoSwitcher, in screen: NSSize) -> NSRect {
        let size = switcher.panelSize
        return NSRect(
            x: ((screen.width - size.width) / 2).rounded(),
            y: ((screen.height - size.height) / 2).rounded(),
            width: size.width.rounded(),
            height: size.height.rounded()
        )
    }

    private func screenImage(collection: DemoStory.Collection, scale: CGFloat, keys: [String] = []) -> CGImage {
        if blurredDesktops[collection] == nil {
            blurredDesktops[collection] = Self.backdrop(for: desktop(collection), scale: desktopScale)
        }
        return Self.composite(
            desktop: desktop(collection),
            blurred: blurredDesktops[collection],
            switcher: switcher,
            size: Self.screen,
            scale: scale,
            keys: keys
        )
    }

    private static func backdrop(for desktop: CGImage, scale: CGFloat) -> CGImage {
        blurred(desktop, radius: 34 * scale, saturation: 1.7)
    }

    private static func composite(
        desktop: CGImage,
        blurred: CGImage?,
        switcher: DemoSwitcher,
        size: NSSize,
        scale: CGFloat,
        keys: [String] = []
    ) -> CGImage {
        let canvas = SceneCanvas(size: size, scale: scale)
        let panel = panelFrame(for: switcher, in: size)
        let radius = SwitcherRenderer.panelCornerRadius
        canvas.draw {
            draw(desktop, in: canvas.bounds)
            withClip(panel, radius: radius) {
                draw(blurred ?? backdrop(for: desktop, scale: CGFloat(desktop.width) / size.width), in: canvas.bounds)
                // The window server adds this darkening for the panel's HUD material.
                fill(panel, NSColor(hex: 0x1d1f25, alpha: 0.38))
                fill(panel, SwitcherBackdropTintView.tintColor)
            }
            draw(switcher.contentImage(scale: max(scale, 2)), in: panel)
            stroke(panel, NSColor.white.withAlphaComponent(0.14), radius: radius)
            drawKeys(keys, centerX: panel.midX, y: (DesktopScene.menuBarHeight + panel.minY) / 2)
        }
        return canvas.image
    }

    private static func drawKeys(_ keys: [String], centerX: CGFloat, y: CGFloat) {
        guard !keys.isEmpty else {
            return
        }
        let height: CGFloat = 50
        let widths = keys.map { max(height, CGFloat($0.count) * 11 + 34) }
        let total = widths.reduce(0, +) + CGFloat(keys.count - 1) * 12
        var x = centerX - total / 2
        for (key, width) in zip(keys, widths) {
            let cap = NSRect(x: x, y: y - height / 2, width: width, height: height)
            drawShadow(under: cap, radius: 11, blur: 16, offset: 5, alpha: 0.45)
            fill(cap, from: NSColor(hex: 0xffffff), to: NSColor(hex: 0xdfe3ec), radius: 11)
            stroke(cap, NSColor.black.withAlphaComponent(0.12), radius: 11)
            text(key, at: NSPoint(x: cap.midX, y: cap.minY + 13), size: 19, weight: .semibold, color: NSColor(hex: 0x23262f), alignment: .center)
            x += width + 12
        }
    }

    private func drawDesk(monitor: CGImage, laptop: CGImage, title: String, in area: NSRect) {
        let monitorScreen = NSRect(x: area.minX + 96, y: area.minY + 14, width: 584, height: 328.5)
        let foot = NSRect(x: monitorScreen.midX - 74, y: monitorScreen.maxY + 74, width: 148, height: 9)
        fill(NSRect(x: monitorScreen.midX - 34, y: monitorScreen.maxY + 6, width: 68, height: 74), from: NSColor(hex: 0x8f97a8), to: NSColor(hex: 0xb9c0cd))
        fill(foot, NSColor(hex: 0xc9ced9), radius: 4)
        device(monitor, screen: monitorScreen, bezel: 12, radius: 14)

        let laptopScreen = NSRect(x: area.minX + 12, y: area.minY + 236, width: 306, height: 191)
        device(laptop, screen: laptopScreen, bezel: 8, radius: 11)
        let base = NSRect(x: laptopScreen.minX - 38, y: laptopScreen.maxY + 8, width: laptopScreen.width + 76, height: 13)
        fill(base, from: NSColor(hex: 0xd5dae4), to: NSColor(hex: 0x939bad), radius: 6)
        text(title, at: NSPoint(x: area.midX, y: area.maxY - 58), size: 27, weight: .semibold, color: .white, alignment: .center)
    }

    private func device(_ image: CGImage, screen: NSRect, bezel: CGFloat, radius: CGFloat) {
        let body = screen.insetBy(dx: -bezel, dy: -bezel)
        drawShadow(under: body, radius: radius, blur: 26, offset: 10, alpha: 0.5)
        fill(body, NSColor(hex: 0x0b0c10), radius: radius)
        stroke(body, NSColor.white.withAlphaComponent(0.22), radius: radius)
        withClip(screen, radius: 4) { draw(image, in: screen) }
    }
}

private extension NSRect {
    func scaled(by factor: CGFloat) -> NSRect {
        NSRect(x: minX * factor, y: minY * factor, width: width * factor, height: height * factor).integral
    }
}
