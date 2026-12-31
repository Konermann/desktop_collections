import AppKit

/// What to do with a download: drag the app out of the disk image, or agree to the question of KDE.
enum InstallScene {
    private static let size = NSSize(width: 690, height: 430)
    private static let ink = NSColor(hex: 0x23272f)

    static func mac(scale: CGFloat) -> CGImage {
        scene(on: .work, scale: scale) {
            let zoom = 0.84, bar = 28.0
            let picture = NSSize(width: 660 * zoom, height: 440 * zoom)
            // The window ends a bit above the lower edge of its picture, like in the Finder.
            let frame = NSRect(x: (size.width - picture.width) / 2, y: 38, width: picture.width, height: bar + 402 * zoom)
            let origin = NSPoint(x: frame.minX, y: frame.minY + bar)
            func place(_ x: Double, _ y: Double) -> NSPoint {
                NSPoint(x: origin.x + x * zoom, y: origin.y + y * zoom)
            }
            window(frame, bar: bar, title: "Desktop Collections", color: .white) {
                for (index, light) in [0xff5f57, 0xfebc2e, 0x28c840].enumerated() {
                    let center = NSPoint(x: frame.minX + 18 + Double(index) * 19, y: frame.minY + bar / 2)
                    fill(square(around: center, side: 11), NSColor(hex: UInt32(light)), radius: 5.5)
                }
                draw(DiskImageScene.image(scale: scale), in: NSRect(origin: origin, size: picture))
                for (icon, name, x) in [
                    (appIcon, "Desktop Collections", DiskImageScene.app.x),
                    (NSWorkspace.shared.icon(forFile: "/Applications"), "Applications", DiskImageScene.applications.x)
                ] {
                    let center = place(x, 196)
                    draw(icon, in: square(around: center, side: 112 * zoom))
                    text(name, at: NSPoint(x: center.x, y: center.y + 60 * zoom), size: 13 * zoom, color: .black, alignment: .center)
                }
            }
            // The app on its way.
            let held = place(386, 212)
            draw(appIcon, in: square(around: held, side: 112 * zoom), alpha: 0.6)
            pointer(at: NSPoint(x: held.x + 8, y: held.y + 8))
        }
    }

    static func linux(scale: CGFloat) -> CGImage {
        scene(on: .study, scale: scale) {
            let frame = NSRect(x: 84, y: 76, width: 522, height: 272), bar = 42.0
            let file = NSRect(x: frame.minX + 28, y: frame.minY + bar + 66, width: 58, height: 76)
            let launch = NSRect(x: frame.maxX - 268, y: frame.maxY - 60, width: 122, height: 42)
            window(frame, bar: bar, title: "Dolphin", color: NSColor(hex: 0xeff0f1)) {
                for (index, shape) in [[(0, 4), (7, 11), (14, 4)], [(0, 11), (7, 4), (14, 11)]].enumerated() {
                    line(shape, from: NSPoint(x: frame.maxX - 98 + Double(index) * 30, y: frame.minY + bar / 2 - 7), width: 2)
                }
                let cross = NSPoint(x: frame.maxX - 36, y: frame.minY + bar / 2 - 6)
                line([(0, 0), (12, 12)], from: cross, width: 2)
                line([(12, 0), (0, 12)], from: cross, width: 2)

                text("Would you like to launch this file?", at: NSPoint(x: frame.minX + 18, y: frame.minY + bar + 20), size: 21, color: ink)
                document(in: file)
                text("desktop-collections-linux.run", at: NSPoint(x: file.maxX + 22, y: file.minY + 13), size: 21, color: ink)
                text("Executable", at: NSPoint(x: file.maxX + 22, y: file.minY + 40), size: 19, color: ink.withAlphaComponent(0.55))
                button("Launch", in: launch, color: .white, border: 0x3daee9)
                button("Cancel", in: launch.offsetBy(dx: 132, dy: 0), color: NSColor(hex: 0xd6ecf8), border: 0x8fcdee)
            }
            pointer(at: NSPoint(x: launch.maxX - 20, y: launch.midY + 4))
        }
    }

    // MARK: - Parts

    private static let appIcon: NSImage = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/DesktopCollections.icns")
        return NSImage(contentsOf: url)!
    }()

    private static func scene(on collection: DemoStory.Collection, scale: CGFloat, content: () -> Void) -> CGImage {
        let canvas = SceneCanvas(size: size, scale: scale)
        let wallpaper = DesktopScene(display: .laptop, collection: collection, size: size).wallpaper(scale: scale)
        canvas.draw {
            draw(wallpaper, in: canvas.bounds)
            content()
        }
        return canvas.image
    }

    private static func window(_ frame: NSRect, bar: Double, title: String, color: NSColor, content: () -> Void) {
        drawShadow(under: frame, radius: 14, blur: 34, offset: 12, alpha: 0.5)
        withClip(frame, radius: 14) {
            fill(frame, color)
            fill(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: bar), NSColor(hex: 0xe1e3e6))
            let size = bar * 0.47
            text(title, at: NSPoint(x: frame.midX, y: frame.minY + (bar - size * 1.2) / 2), size: size, weight: .medium, color: ink, alignment: .center)
            content()
        }
        stroke(frame, NSColor.black.withAlphaComponent(0.18), radius: 14)
    }

    private static func button(_ title: String, in frame: NSRect, color: NSColor, border: UInt32) {
        fill(frame, color, radius: 7)
        stroke(frame, NSColor(hex: border), radius: 7, width: 2)
        text(title, at: NSPoint(x: frame.midX, y: frame.minY + 8), size: 21, color: ink, alignment: .center)
    }

    /// The icon of KDE for a program.
    private static func document(in frame: NSRect) {
        let fold = 16.0
        let sheet = NSBezierPath()
        sheet.move(to: frame.origin)
        for (x, y) in [(frame.maxX - fold, frame.minY), (frame.maxX, frame.minY + fold), (frame.maxX, frame.maxY), (frame.minX, frame.maxY)] {
            sheet.line(to: NSPoint(x: x, y: y))
        }
        sheet.close()
        NSColor(hex: 0x545658).setFill()
        sheet.fill()
        let corner = NSBezierPath()
        corner.move(to: NSPoint(x: frame.maxX - fold, y: frame.minY))
        corner.line(to: NSPoint(x: frame.maxX - fold, y: frame.minY + fold))
        corner.line(to: NSPoint(x: frame.maxX, y: frame.minY + fold))
        corner.close()
        NSColor(hex: 0xa9abad).setFill()
        corner.fill()
        let program = NSRect(x: frame.midX - 17, y: frame.midY - 9, width: 34, height: 28)
        stroke(program, .white, radius: 2, width: 2)
        fill(NSRect(x: program.minX, y: program.minY, width: program.width, height: 6), .white)
        fill(NSRect(x: program.midX - 1.5, y: program.minY + 10, width: 3, height: 8), .white)
        fill(NSRect(x: program.midX - 1.5, y: program.minY + 20, width: 3, height: 3), .white)
    }

    private static func line(_ points: [(Int, Int)], from origin: NSPoint, width: Double) {
        let path = NSBezierPath()
        for (index, point) in points.enumerated() {
            let place = NSPoint(x: origin.x + Double(point.0), y: origin.y + Double(point.1))
            index == 0 ? path.move(to: place) : path.line(to: place)
        }
        path.lineWidth = width
        ink.setStroke()
        path.stroke()
    }

    private static func square(around center: NSPoint, side: Double) -> NSRect {
        NSRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
    }

    /// - Parameter point: The place to which it points.
    private static func pointer(at point: NSPoint) {
        let path = NSBezierPath()
        path.move(to: point)
        for (x, y) in [(0, 40), (9, 31.5), (16, 47), (23.5, 43.5), (16.5, 28.5), (29, 28.5)] {
            path.line(to: NSPoint(x: point.x + x, y: point.y + y))
        }
        path.close()
        path.lineWidth = 5
        path.lineJoinStyle = .round
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        shadow.shadowBlurRadius = 8
        shadow.set()
        NSColor.white.setStroke()
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.black.setFill()
        path.fill()
    }
}
