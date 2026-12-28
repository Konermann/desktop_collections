import Foundation

/// Tiles of the same size in centered lines.
struct SwitcherTileGrid: Equatable {
    var itemSize: NSSize
    var horizontalSpacing: CGFloat
    var verticalSpacing: CGFloat

    func columns(in width: CGFloat) -> Int {
        max(1, Int((max(width, itemSize.width) + horizontalSpacing) / (itemSize.width + horizontalSpacing)))
    }

    func width(columns: Int) -> CGFloat {
        CGFloat(columns) * itemSize.width + CGFloat(max(columns - 1, 0)) * horizontalSpacing
    }

    /// Without any apps, there is a line that says so.
    func height(items: Int, in width: CGFloat) -> CGFloat {
        let columns = columns(in: width)
        let lines = (max(items, 1) + columns - 1) / columns
        return CGFloat(lines) * itemSize.height + CGFloat(max(lines - 1, 0)) * verticalSpacing
    }
}
