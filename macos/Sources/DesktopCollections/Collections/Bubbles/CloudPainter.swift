import CoreGraphics
import Foundation

/// Draws clouds into a small picture, which the graphics card then enlarges. That is enough for soft shapes, and
/// takes less than a millisecond.
final class CloudPainter {
    /// The tool that draws the pictures of the user guide takes a finer one, because it has no graphics card.
    static var pointsPerPixel: Float = 3

    /// The area of the picture. It can be slightly larger than the wanted one.
    let size: CGSize
    private let width: Int
    private let height: Int
    private var depths: [Float]
    /// The sum of all colors at a pixel, weighted with how visible each one is there, and the sum of the weights.
    private var colors: [SIMD4<Float>]
    /// How much of the background still shines through.
    private var clear: [Float]

    init(size: CGSize) {
        width = max(Int((Float(size.width) / Self.pointsPerPixel).rounded(.up)), 1)
        height = max(Int((Float(size.height) / Self.pointsPerPixel).rounded(.up)), 1)
        self.size = CGSize(
            width: CGFloat(Float(width) * Self.pointsPerPixel),
            height: CGFloat(Float(height) * Self.pointsPerPixel)
        )
        depths = Array(repeating: 0, count: width)
        colors = Array(repeating: .zero, count: width * height)
        clear = Array(repeating: 1, count: width * height)
    }

    /// Where clouds overlap, their colors mix evenly, no matter which one comes first.
    func picture(of clouds: [BubbleCloud]) -> CGImage? {
        colors.withUnsafeMutableBufferPointer { $0.update(repeating: .zero) }
        clear.withUnsafeMutableBufferPointer { $0.update(repeating: 1) }
        for cloud in clouds where cloud.strength + cloud.rim > 0 {
            add(cloud)
        }
        return makePicture()
    }

    private func add(_ cloud: BubbleCloud) {
        let frame = cloud.frame
        let scale = Self.pointsPerPixel
        let columns = Self.pixels(from: frame.minX, to: frame.maxX, of: width)
        let rows = Self.pixels(from: frame.minY, to: frame.maxY, of: height)
        guard !columns.isEmpty, !rows.isEmpty else {
            return
        }
        let edge = BubbleCloud.edge
        depths.withUnsafeMutableBufferPointer { buffer in
            let depths = UnsafeMutableBufferPointer(rebasing: buffer[0..<columns.count])
            colors.withUnsafeMutableBufferPointer { colors in
                clear.withUnsafeMutableBufferPointer { clear in
                    for row in rows {
                        cloud.measure(depths, x: (Float(columns.lowerBound) + 0.5) * scale, step: scale, y: (Float(row) + 0.5) * scale)
                        let start = row * width + columns.lowerBound
                        for index in depths.indices where depths[index] > -edge {
                            let t = min((depths[index] + edge) / (2 * edge), 1)
                            let visible = t * t * t * (t * (t * 6 - 15) + 10)
                            let inside = max(depths[index] - 2, 0) / 16
                            let weight = visible * min(cloud.strength + cloud.rim / (1 + inside * inside), 1)
                            colors[start + index] += SIMD4(cloud.color, 1) * weight
                            clear[start + index] *= 1 - weight
                        }
                    }
                }
            }
        }
    }

    /// Which of the pixels lie between two points. A cloud can also be beside the picture.
    private static func pixels(from start: CGFloat, to end: CGFloat, of count: Int) -> Range<Int> {
        let first = min(max(Int(Float(start) / pointsPerPixel), 0), count)
        return first..<min(max(Int(Float(end) / pointsPerPixel) + 1, first), count)
    }

    private func makePicture() -> CGImage? {
        var bytes = Data(count: width * height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let pixels = buffer.bindMemory(to: UInt32.self)
            for index in colors.indices where colors[index].w > 0 {
                let alpha = 1 - clear[index]
                let color = colors[index] * (alpha / colors[index].w * 255) + 0.5
                pixels[index] = UInt32(color.x) | UInt32(color.y) << 8 | UInt32(color.z) << 16 | UInt32(alpha * 255 + 0.5) << 24
            }
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: bytes as CFData) else {
            return nil
        }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}
