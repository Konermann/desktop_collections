import AppKit

/// The corner of a Mac keyboard next to that of a PC. The keys have different names, but the same
/// place, so the switcher feels the same on both systems.
enum KeyboardScene {
    private struct Key {
        var label: String
        var width: CGFloat = 96
        var color: UInt32?
        var symbol = ""
    }

    private static let open: UInt32 = 0x3b82f6
    private static let quickAccess: UInt32 = 0x8b5cf6

    static func image(scale: CGFloat) -> CGImage {
        let canvas = SceneCanvas(size: NSSize(width: 1500, height: 470), scale: scale)
        canvas.draw {
            fill(canvas.bounds, from: NSColor(hex: 0x141a2b), to: NSColor(hex: 0x222a44))
            keyboard("Mac", at: NSPoint(x: 70, y: 96), bottom: [
                Key(label: "control", symbol: "⌃"),
                Key(label: "option", color: open, symbol: "⌥"),
                Key(label: "command", width: 118, color: quickAccess, symbol: "⌘"),
                Key(label: "", width: 272)
            ])
            keyboard("Linux", at: NSPoint(x: 800, y: 96), bottom: [
                Key(label: "Ctrl"),
                Key(label: "Meta", color: open),
                Key(label: "Alt", width: 118, color: quickAccess),
                Key(label: "", width: 272)
            ])
            legend("Open the switcher", color: open, centerX: 560)
            legend("Go to Quick Access", color: quickAccess, centerX: 960)
        }
        return canvas.image
    }

    private static func keyboard(_ title: String, at origin: NSPoint, bottom: [Key]) {
        text(title, at: NSPoint(x: origin.x, y: origin.y - 54), size: 27, weight: .semibold, color: .white)
        let rows: [[Key]] = [
            [Key(label: "tab", width: 146, color: open, symbol: "⇥"), Key(label: "Q"), Key(label: "W"), Key(label: "E"), Key(label: "R", width: 134)],
            bottom
        ]
        for (row, keys) in rows.enumerated() {
            var x = origin.x
            for key in keys {
                cap(key, in: NSRect(x: x, y: origin.y + CGFloat(row) * 112, width: key.width, height: 100))
                x += key.width + 14
            }
        }
    }

    private static func cap(_ key: Key, in frame: NSRect) {
        drawShadow(under: frame, radius: 14, blur: 14, offset: 6, alpha: 0.5)
        if let color = key.color {
            let base = NSColor(hex: color)
            fill(frame, from: base.blended(withFraction: 0.22, of: .white) ?? base, to: base, radius: 14)
        } else {
            fill(frame, from: NSColor(hex: 0x3a4157), to: NSColor(hex: 0x2c3247), radius: 14)
        }
        stroke(frame, NSColor.white.withAlphaComponent(key.color == nil ? 0.1 : 0.35), radius: 14)
        let ink = key.color == nil ? NSColor(hex: 0x959db0) : NSColor.white
        if key.symbol.isEmpty {
            text(key.label, at: NSPoint(x: frame.midX, y: frame.midY - 14), size: 23, weight: .semibold, color: ink, alignment: .center)
        } else {
            text(key.symbol, at: NSPoint(x: frame.midX, y: frame.minY + 14), size: 27, weight: .medium, color: ink, alignment: .center)
            text(key.label, at: NSPoint(x: frame.midX, y: frame.maxY - 38), size: 19, weight: .semibold, color: ink, alignment: .center)
        }
    }

    private static func legend(_ title: String, color: UInt32, centerX: CGFloat) {
        let width = text(title, at: NSPoint(x: centerX + 16, y: 384), size: 25, weight: .medium, color: .white, alignment: .center).width
        fill(NSRect(x: centerX + 16 - width / 2 - 36, y: 390, width: 22, height: 22), NSColor(hex: color), radius: 6)
    }
}
