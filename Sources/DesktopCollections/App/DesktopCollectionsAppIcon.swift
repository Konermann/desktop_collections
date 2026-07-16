import AppKit

enum DesktopCollectionsAppIcon {
    static func make() -> NSImage {
        let canvasSize = NSSize(width: 512, height: 512)
        let image = NSImage(size: canvasSize)
        image.lockFocus()
        defer { image.unlockFocus() }

        NSGraphicsContext.current?.imageInterpolation = .high
        let backgroundRect = NSRect(x: 28, y: 28, width: 456, height: 456)
        let background = NSBezierPath(
            roundedRect: backgroundRect,
            xRadius: 104,
            yRadius: 104
        )
        NSColor(
            calibratedRed: 0.08,
            green: 0.34,
            blue: 0.62,
            alpha: 1
        ).setFill()
        background.fill()

        let symbolConfiguration = NSImage.SymbolConfiguration(
            pointSize: 250,
            weight: .medium
        ).applying(NSImage.SymbolConfiguration(hierarchicalColor: .white))
        if let symbol = NSImage(
            systemSymbolName: "rectangle.3.group",
            accessibilityDescription: "Desktop Collections"
        )?.withSymbolConfiguration(symbolConfiguration) {
            drawCentered(symbol, in: NSRect(x: 104, y: 126, width: 304, height: 260))
        }

        image.isTemplate = false
        return image
    }

    private static func drawCentered(_ image: NSImage, in bounds: NSRect) {
        let sourceSize = image.size
        guard sourceSize.width > 0, sourceSize.height > 0 else {
            return
        }
        let scale = min(bounds.width / sourceSize.width, bounds.height / sourceSize.height)
        let size = NSSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
        let destination = NSRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        image.draw(in: destination)
    }
}
