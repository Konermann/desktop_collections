import CoreGraphics

/// Places drawn displays like the real ones on the desk.
enum DisplayArrangement {
    /// Below each screen are its foot and its name.
    static let footHeight: CGFloat = 34
    /// Displays touch each other in macOS, drawn ones need some space.
    static let gap: CGFloat = 12
    private static let largestScreen: CGFloat = 176

    /// - Parameter frames: As macOS reports them, with the origin at the bottom.
    /// - Returns: The screens, with the origin at the top.
    static func screens(_ frames: [CGRect], in available: CGSize) -> [CGRect] {
        guard let first = frames.first, frames.allSatisfy({ $0.width > 0 && $0.height > 0 }) else {
            return []
        }
        let whole = frames.dropFirst().reduce(first) { $0.union($1) }
        let levels = frames.map { level(of: $0, in: frames) }
        let footSpace = footHeight * CGFloat((levels.max() ?? 0) + 1)
        let widest = frames.map(\.width).max() ?? 1
        let scale = min(
            available.width / whole.width,
            max(available.height - footSpace, 1) / whole.height,
            largestScreen / widest
        )
        return zip(frames, levels).map { frame, level in
            CGRect(
                x: (frame.minX - whole.minX) * scale + gap / 2,
                y: (whole.maxY - frame.maxY) * scale + footHeight * CGFloat(level),
                width: frame.width * scale - gap,
                height: frame.height * scale
            )
        }
    }

    /// How many rows of displays are above this one.
    private static func level(of frame: CGRect, in frames: [CGRect]) -> Int {
        frames.filter { $0.minY >= frame.maxY - 1 }.map { level(of: $0, in: frames) + 1 }.max() ?? 0
    }

    static func size(of screens: [CGRect]) -> CGSize {
        CGSize(
            width: (screens.map(\.maxX).max() ?? 0) + gap / 2,
            height: (screens.map(\.maxY).max() ?? 0) + footHeight
        )
    }
}
