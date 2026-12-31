import AppKit
import ImageIO
import UniformTypeIdentifiers

private func sourcePNGData(pixelSize: Int) -> Data? {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        return nil
    }

    let canvasSize = NSSize(width: pixelSize, height: pixelSize)
    let scale = CGFloat(pixelSize) / 512
    bitmap.size = canvasSize
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high

    let background = NSBezierPath(
        roundedRect: NSRect(x: 28, y: 28, width: 456, height: 456).scaled(by: scale),
        xRadius: 104 * scale,
        yRadius: 104 * scale
    )
    NSColor(calibratedRed: 0.08, green: 0.34, blue: 0.62, alpha: 1).setFill()
    background.fill()

    let configuration = NSImage.SymbolConfiguration(
        pointSize: 250 * scale,
        weight: .medium
    ).applying(NSImage.SymbolConfiguration(hierarchicalColor: .white))
    if let symbol = NSImage(
        systemSymbolName: "rectangle.3.group",
        accessibilityDescription: "Desktop Collections"
    )?.withSymbolConfiguration(configuration) {
        symbol.drawCentered(
            in: NSRect(x: 104, y: 126, width: 304, height: 260).scaled(by: scale)
        )
    }

    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])
}

private func resizedPNGData(source: CGImage, pixelSize: Int) -> Data? {
    guard let context = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }

    context.interpolationQuality = .high
    context.draw(source, in: CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    guard let image = context.makeImage() else {
        return nil
    }

    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        data,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        return nil
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        return nil
    }
    return data as Data
}

private func appendUInt32(_ value: UInt32, to data: inout Data) {
    var bigEndian = value.bigEndian
    withUnsafeBytes(of: &bigEndian) { data.append(contentsOf: $0) }
}

private func appendEntry(type: String, image: Data, to data: inout Data) {
    data.append(contentsOf: type.utf8)
    appendUInt32(UInt32(image.count + 8), to: &data)
    data.append(image)
}

private extension NSRect {
    func scaled(by scale: CGFloat) -> NSRect {
        NSRect(
            x: origin.x * scale,
            y: origin.y * scale,
            width: size.width * scale,
            height: size.height * scale
        )
    }
}

private extension NSImage {
    func drawCentered(in bounds: NSRect) {
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let destinationSize = NSSize(width: size.width * scale, height: size.height * scale)
        draw(in: NSRect(
            x: bounds.midX - destinationSize.width / 2,
            y: bounds.midY - destinationSize.height / 2,
            width: destinationSize.width,
            height: destinationSize.height
        ))
    }
}

guard CommandLine.arguments.count == 2,
      let sourceData = sourcePNGData(pixelSize: 1024),
      let source = CGImageSourceCreateWithData(sourceData as CFData, nil),
      let sourceImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fputs("usage: generate-icon <output.icns>\n", stderr)
    exit(1)
}

// Without a picture for 16 and 32 pixels, for which macOS shows colored noise if it is a PNG file. It takes the next larger
// one instead.
let representations: [(String, Int)] = [
    ("ic11", 32), ("ic12", 64),
    ("ic07", 128), ("ic13", 256),
    ("ic08", 256), ("ic14", 512),
    ("ic09", 512), ("ic10", 1024)
]
var entries = Data()
for (type, pixelSize) in representations {
    guard let image = resizedPNGData(source: sourceImage, pixelSize: pixelSize) else {
        fputs("could not render \(pixelSize)-pixel app icon\n", stderr)
        exit(1)
    }
    appendEntry(type: type, image: image, to: &entries)
}

var icon = Data("icns".utf8)
appendUInt32(UInt32(entries.count + 8), to: &icon)
icon.append(entries)
do {
    try icon.write(
        to: URL(fileURLWithPath: CommandLine.arguments[1]),
        options: .atomic
    )
} catch {
    fputs("could not write app icon: \(error.localizedDescription)\n", stderr)
    exit(1)
}
