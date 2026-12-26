import AppKit
import CoreImage

/// Bitmap with its origin at the top left, measured in points.
final class SceneCanvas {
    let size: NSSize
    let scale: CGFloat
    private let context: CGContext

    init(size: NSSize, scale: CGFloat) {
        self.size = size
        self.scale = scale
        context = CGContext(
            data: nil,
            width: Int((size.width * scale).rounded()),
            height: Int((size.height * scale).rounded()),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.interpolationQuality = .high
        context.translateBy(x: 0, y: size.height * scale)
        context.scaleBy(x: scale, y: -scale)
    }

    var bounds: NSRect {
        NSRect(origin: .zero, size: size)
    }

    var image: CGImage {
        context.makeImage()!
    }

    func draw(_ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance(body)
        NSGraphicsContext.restoreGraphicsState()
    }
}

// MARK: - Drawing helpers for flipped contexts

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: alpha
        )
    }
}

func withClip(_ rect: NSRect, radius: CGFloat = 0, _ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
    body()
    NSGraphicsContext.restoreGraphicsState()
}

func fill(_ rect: NSRect, _ color: NSColor, radius: CGFloat = 0) {
    color.setFill()
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
}

func fill(_ rect: NSRect, from top: NSColor, to bottom: NSColor, radius: CGFloat = 0, angle: CGFloat = 90) {
    NSGradient(starting: top, ending: bottom)?.draw(
        in: NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius),
        angle: angle
    )
}

func stroke(_ rect: NSRect, _ color: NSColor, radius: CGFloat, width: CGFloat = 1) {
    color.setStroke()
    let inset = width / 2
    let path = NSBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), xRadius: radius, yRadius: radius)
    path.lineWidth = width
    path.stroke()
}

func drawShadow(under rect: NSRect, radius: CGFloat, blur: CGFloat, offset: CGFloat, alpha: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(alpha)
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: 0, height: -offset)
    shadow.set()
    fill(rect, .black, radius: radius)
    NSGraphicsContext.restoreGraphicsState()
}

func draw(_ image: CGImage, in rect: NSRect, alpha: CGFloat = 1) {
    guard let context = NSGraphicsContext.current?.cgContext else {
        return
    }
    context.saveGState()
    context.setAlpha(alpha)
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(image, in: NSRect(origin: .zero, size: rect.size))
    context.restoreGState()
}

func draw(_ image: NSImage, in rect: NSRect, alpha: CGFloat = 1) {
    image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: [
        .interpolation: NSImageInterpolation.high.rawValue
    ])
}

@discardableResult
func text(
    _ string: String,
    at point: NSPoint,
    size: CGFloat,
    weight: NSFont.Weight = .regular,
    color: NSColor,
    alignment: NSTextAlignment = .left,
    monospaced: Bool = false,
    maxWidth: CGFloat = .greatestFiniteMagnitude
) -> NSSize {
    let paragraph = NSMutableParagraphStyle()
    paragraph.lineBreakMode = .byTruncatingTail
    let font = monospaced ?
        NSFont.monospacedSystemFont(ofSize: size, weight: weight) :
        NSFont.systemFont(ofSize: size, weight: weight)
    let value = NSAttributedString(string: string, attributes: [
        .font: font, .foregroundColor: color, .paragraphStyle: paragraph
    ])
    var bounds = value.size()
    bounds.width = min(ceil(bounds.width), maxWidth)
    let x: CGFloat = switch alignment {
    case .center: point.x - bounds.width / 2
    case .right: point.x - bounds.width
    default: point.x
    }
    value.draw(in: NSRect(x: x, y: point.y, width: bounds.width, height: ceil(bounds.height)))
    return bounds
}

/// Pass a badge color for symbols such as "checkmark.circle.fill", which consist of two layers.
func symbol(
    _ name: String,
    center: NSPoint,
    size: CGFloat,
    weight: NSFont.Weight = .medium,
    color: NSColor,
    badge: NSColor? = nil
) {
    let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
        .applying(NSImage.SymbolConfiguration(paletteColors: [badge, color].compactMap { $0 }))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(configuration) else {
        return
    }
    draw(image, in: NSRect(
        x: center.x - image.size.width / 2,
        y: center.y - image.size.height / 2,
        width: image.size.width,
        height: image.size.height
    ))
}

/// Text-like bars for content that is too small to read anyway.
func textLines(in rect: NSRect, widths: [CGFloat], height: CGFloat = 7, gap: CGFloat = 9, color: NSColor) {
    for (index, width) in widths.enumerated() {
        fill(
            NSRect(x: rect.minX, y: rect.minY + CGFloat(index) * (height + gap), width: rect.width * width, height: height),
            color,
            radius: height / 2
        )
    }
}

// MARK: - Icons and blur

enum SceneIcons {
    /// Icon services load artwork in the background and draw a placeholder first. Wait for the final
    /// image, or the screenshots would contain empty tiles.
    static func preload(_ paths: [String], timeout: TimeInterval = 15) {
        let deadline = Date().addingTimeInterval(timeout)
        var pending = Dictionary(uniqueKeysWithValues: Set(paths).map { ($0, Data()) })
        var stableRounds: [String: Int] = [:]
        while !pending.isEmpty, Date() < deadline {
            for (path, previous) in pending {
                let current = fingerprint(of: path)
                stableRounds[path] = current == previous ? stableRounds[path, default: 0] + 1 : 0
                pending[path] = stableRounds[path, default: 0] >= 4 ? nil : current
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        if !pending.isEmpty {
            fputs("warning: icons kept changing: \(pending.keys.sorted())\n", stderr)
        }
    }

    static func icon(for app: DemoStory.App) -> NSImage {
        SwitcherIconCache.shared.icon(forFilePath: DemoStory.bundleURL(for: app).path)!
    }

    private static func fingerprint(of path: String) -> Data {
        guard let icon = SwitcherIconCache.shared.icon(forFilePath: path) else {
            return Data()
        }
        // Every size loads on its own, so check the ones the scenes use.
        return [32, 64, 128, 256].reduce(into: Data()) { result, side in
            let canvas = SceneCanvas(size: NSSize(width: side, height: side), scale: 1)
            canvas.draw { draw(icon, in: canvas.bounds) }
            result.append(canvas.image.dataProvider?.data as Data? ?? Data())
        }
    }
}

func blurred(_ image: CGImage, radius: CGFloat, saturation: CGFloat) -> CGImage {
    let input = CIImage(cgImage: image)
    let output = input
        .clampedToExtent()
        .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
        .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: saturation])
        .cropped(to: input.extent)
    return CIContext().createCGImage(output, from: input.extent)!
}
