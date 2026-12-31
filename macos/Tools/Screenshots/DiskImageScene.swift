import AppKit

/// The background of the window that the disk image opens: from one bubble into the other, in the look of the page
/// "Collections". The Finder adds the icons and their names, see macos/scripts/disk_image_layout.py.
enum DiskImageScene {
    /// Higher than the window, whose title bar does not have the same height on every macOS.
    private static let size = NSSize(width: 660, height: 440)
    private static let radius = 114.0
    /// Below the middle of the icon, because its name belongs into the bubble as well.
    static let app = CGPoint(x: 176, y: 206)
    static let applications = CGPoint(x: 484, y: 206)

    static func image(scale: CGFloat) -> CGImage {
        let canvas = SceneCanvas(size: size, scale: scale)
        let bubbles = CloudRenderer.shared!.picture(
            of: [bubble(at: app, .collection(0), seed: 1), bubble(at: applications, .quickAccess, seed: 4)],
            .init(time: 4), size: size, scale: scale
        )!
        let middle = size.width / 2
        canvas.draw {
            fill(canvas.bounds, from: NSColor(hex: 0xffffff), to: NSColor(hex: 0xeef2fb))
            draw(bubbles, in: canvas.bounds)
            text(
                "Drag the app into Applications", at: NSPoint(x: middle, y: 30), size: 21, weight: .semibold,
                color: ink(0.85), alignment: .center
            )
            // Goes from the color of one bubble to that of the other.
            for (index, color) in [0x8b5cf6, 0x4b70fb, 0x0a84ff].enumerated() {
                let place = NSPoint(x: middle + Double(index - 1) * 17, y: app.y - 10)
                symbol(
                    "chevron.right", center: place, size: 25, weight: .semibold,
                    color: NSColor(hex: UInt32(color), alpha: 0.6 + 0.2 * Double(index))
                )
            }
            // Without the first line, many would choose the blue button of macOS, "Move to Trash".
            hint("macOS blocks the first start. Choose *Done*, then:", y: 344)
            hint("*System Settings > Privacy & Security > Open Anyway*", y: 362)
        }
        return canvas.image
    }

    /// - Parameter text: What is between two stars, the user finds on the screen.
    private static func hint(_ text: String, y: Double) {
        let line = NSMutableAttributedString()
        for (index, part) in text.components(separatedBy: "*").enumerated() {
            let isName = index % 2 == 1
            line.append(NSAttributedString(string: part, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: isName ? .semibold : .regular),
                .foregroundColor: ink(isName ? 0.75 : 0.6)
            ]))
        }
        line.draw(at: NSPoint(x: (size.width - line.size().width) / 2, y: y))
    }

    private static func ink(_ strength: Double) -> NSColor {
        NSColor.black.withAlphaComponent(strength)
    }

    private static func bubble(at center: CGPoint, _ color: BubbleColor, seed: Double) -> BubbleCloud {
        var cloud = BubbleCloud()
        cloud.color = color
        cloud.seed = Float(seed)
        cloud.add(.init(center: center, radius: radius), waves: CloudWaves(seed: seed, time: 4))
        return cloud
    }
}
