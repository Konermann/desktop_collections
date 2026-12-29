import AppKit
import IOSurface

/// A picture for a layer, in memory that the app shares with macOS.
///
/// A layer copies any other picture before it shows it, so that each one takes twice the memory.
enum SharedPicture {
    /// - Parameter draw: Draws in pixels, starting at the bottom left.
    static func draw(pixelsWide: Int, pixelsHigh: Int, _ draw: (CGContext) -> Void) -> IOSurface? {
        guard let colors = CGColorSpace(name: CGColorSpace.displayP3),
              let picture = IOSurface(properties: [
                  .width: pixelsWide,
                  .height: pixelsHigh,
                  .bytesPerElement: 4,
                  .pixelFormat: kCVPixelFormatType_32BGRA
              ]) else {
            return nil
        }
        picture.lock(options: [], seed: nil)
        defer { picture.unlock(options: [], seed: nil) }
        guard let context = CGContext(
            data: picture.baseAddress,
            width: pixelsWide,
            height: pixelsHigh,
            bitsPerComponent: 8,
            bytesPerRow: picture.bytesPerRow,
            space: colors,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return nil
        }
        draw(context)
        if let colorsOfPicture = colors.copyPropertyList() {
            picture.setAttachment(colorsOfPicture, forKey: kIOSurfaceColorSpace as String)
        }
        return picture
    }
}
