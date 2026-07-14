import AppKit

struct SwitcherAppGridLayout {
    var itemSize = NSSize(width: 82, height: 96)
    var spacing: CGFloat = 10

    func columnCount(for width: CGFloat) -> Int {
        let effectiveWidth = max(floor(width), itemSize.width)
        return max(1, Int((effectiveWidth + spacing) / (itemSize.width + spacing)))
    }

    func height(itemCount: Int, width: CGFloat) -> CGFloat {
        guard itemCount > 0 else {
            return 0
        }
        let rows = Int(ceil(Double(itemCount) / Double(columnCount(for: width))))
        return CGFloat(rows) * itemSize.height + CGFloat(max(0, rows - 1)) * spacing
    }

    func itemFrame(at index: Int, width: CGFloat) -> NSRect {
        let columns = columnCount(for: width)
        let column = index % columns
        let row = index / columns
        return NSRect(
            x: CGFloat(column) * (itemSize.width + spacing),
            y: CGFloat(row) * (itemSize.height + spacing),
            width: itemSize.width,
            height: itemSize.height
        )
    }

    func itemIndex(at point: NSPoint, itemCount: Int, width: CGFloat) -> Int? {
        guard itemCount > 0 else {
            return nil
        }
        return (0..<itemCount).last { itemFrame(at: $0, width: width).contains(point) }
    }
}
