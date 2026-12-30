import AppKit

/// One display with wallpaper, menu bar, Dock and app windows. All of it is drawn, so the images
/// contain no Apple wallpaper and nothing from the computer that runs the generator.
struct DesktopScene {
    static let menuBarHeight: CGFloat = 30
    static let dockHeight: CGFloat = 82

    var display: DemoStory.Display
    var collection: DemoStory.Collection
    var size: NSSize
    /// App that was just chosen, so its window is in front.
    var chosenApp: String?

    /// The last one is in front.
    private var windows: [DemoWindow] {
        let all = DemoWindows.windows(display: display, collection: collection)
        return all.filter { $0.app != chosenApp } + all.filter { $0.app == chosenApp }
    }

    /// Wallpaper only, for close-ups that should not show half a window.
    func wallpaper(scale: CGFloat) -> CGImage {
        let canvas = SceneCanvas(size: size, scale: scale)
        canvas.draw { drawWallpaper(in: canvas.bounds) }
        return canvas.image
    }

    /// Area between menu bar and Dock, in the coordinates of the scene.
    static func visibleFrame(for size: NSSize) -> NSRect {
        NSRect(x: 0, y: menuBarHeight, width: size.width, height: size.height - menuBarHeight - dockHeight)
    }

    func image(scale: CGFloat) -> CGImage {
        let canvas = SceneCanvas(size: size, scale: scale)
        canvas.draw {
            drawWallpaper(in: canvas.bounds)
            for window in windows {
                window.draw(in: Self.visibleFrame(for: size))
            }
            drawMenuBar(in: canvas.bounds)
            drawDock(in: canvas.bounds)
        }
        return canvas.image
    }

    // MARK: - Wallpaper

    /// Every collection has its own colors, so a desktop change is visible at a glance.
    private var palette: [UInt32] {
        switch collection {
        case .work: [0x0b1f4b, 0x1f4ea3, 0x3f7fd9, 0x7a6ff0, 0xc07cf0, 0xf5a6c8]
        case .study: [0x06302f, 0x0d5c55, 0x1f8f78, 0x55b98a, 0xa9d98b, 0xf3e6a0]
        case .personal: [0x3a1145, 0x7a1f5c, 0xc23a63, 0xee6c55, 0xf9a35a, 0xfbd48a]
        }
    }

    private func drawWallpaper(in bounds: NSRect) {
        let colors = palette.map { NSColor(hex: $0) }
        NSGradient(colors: [colors[0], colors[1], colors[3]])?.draw(in: bounds, angle: 78)
        let waves: [(start: CGFloat, height: CGFloat, phase: CGFloat, top: Int, bottom: Int)] = [
            (0.34, 0.16, 0.4, 2, 1), (0.48, 0.15, 2.1, 3, 2), (0.62, 0.13, 3.7, 4, 3), (0.76, 0.11, 5.2, 5, 4)
        ]
        for wave in waves {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: bounds.minX, y: bounds.maxY))
            for step in 0...80 {
                let progress = CGFloat(step) / 80
                let swing = sin(progress * .pi * 2.1 + wave.phase) * 0.6 + sin(progress * .pi * 3.7 + wave.phase * 1.7) * 0.25
                path.line(to: NSPoint(
                    x: bounds.minX + bounds.width * progress,
                    y: bounds.minY + bounds.height * (wave.start + wave.height * swing)
                ))
            }
            path.line(to: NSPoint(x: bounds.maxX, y: bounds.maxY))
            path.close()
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = colors[0].withAlphaComponent(0.55)
            shadow.shadowBlurRadius = 60
            shadow.shadowOffset = NSSize(width: 0, height: 10)
            shadow.set()
            colors[wave.bottom].setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSGradient(starting: colors[wave.top], ending: colors[wave.bottom])?.draw(in: path, angle: 70)
        }
    }

    // MARK: - Menu bar and Dock

    private func drawMenuBar(in bounds: NSRect) {
        let bar = NSRect(x: 0, y: 0, width: bounds.width, height: Self.menuBarHeight)
        fill(bar, NSColor.black.withAlphaComponent(0.22))
        let white = NSColor.white
        var x: CGFloat = 22
        symbol("apple.logo", center: NSPoint(x: x, y: bar.midY - 1), size: 14, color: white)
        x += 20
        let frontApp = windows.last?.app ?? "Finder"
        for (index, title) in [frontApp, "File", "Edit", "View", "Window", "Help"].enumerated() {
            x += text(title, at: NSPoint(x: x, y: 6), size: 13.5, weight: index == 0 ? .bold : .medium, color: white).width + 18
        }
        var right = bounds.width - 18
        right -= text("Mon 09:41", at: NSPoint(x: right, y: 6), size: 13.5, weight: .medium, color: white, alignment: .right).width + 20
        for name in ["switch.2", "magnifyingglass", "wifi", "battery.75percent", "rectangle.3.group"] {
            symbol(name, center: NSPoint(x: right, y: bar.midY), size: 13.5, color: white)
            right -= 34
        }
    }

    private func drawDock(in bounds: NSRect) {
        let icon: CGFloat = 50
        let gap: CGFloat = 10
        let apps = ["Finder", "Google Chrome", "Firefox", "Safari", "Outlook", "WhatsApp", "VS Code", "Word", "Notes", "Calendar", "Music", "Photos"]
            .compactMap { name in DemoStory.apps.first { $0.name == name } }
        let width = CGFloat(apps.count) * (icon + gap) + gap
        let dock = NSRect(x: (bounds.width - width) / 2, y: bounds.maxY - icon - 24, width: width, height: icon + 18)
        fill(dock, NSColor.white.withAlphaComponent(0.24), radius: 20)
        stroke(dock, NSColor.white.withAlphaComponent(0.28), radius: 20)
        for (index, app) in apps.enumerated() {
            let frame = NSRect(x: dock.minX + gap + CGFloat(index) * (icon + gap), y: dock.minY + 7, width: icon, height: icon)
            draw(SceneIcons.icon(for: app), in: frame)
            if !app.windows.isEmpty {
                fill(NSRect(x: frame.midX - 2, y: dock.maxY - 7, width: 4, height: 4), NSColor.white.withAlphaComponent(0.85), radius: 2)
            }
        }
    }
}
