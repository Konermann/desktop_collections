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

/// Where the running apps without a place are: beside the apps of the current collection if both fit into one
/// line, otherwise below them.
struct SwitcherUnsortedPlacement: Equatable {
    var isBeside: Bool
    /// Width of the space for the apps of the collection and their title.
    var ownWidth: CGFloat
    /// Width of the group with its border.
    var groupWidth: CGFloat
    /// Height of its icons without the title.
    var iconsHeight: CGFloat
    /// Space between the two, and between the border of the group and its icons.
    var gap: CGFloat
    var padding: CGFloat

    var totalWidth: CGFloat {
        isBeside ? ownWidth + gap + groupWidth : ownWidth
    }
}

/// Sizes of the current row before it is known how large its icons are.
struct SwitcherCurrentRowLayout {
    /// Rounding must never push the last icon into the next line.
    static let margin: CGFloat = 2
    private static let gap: CGFloat = 18
    private static let padding: CGFloat = 10

    private let ownCount: Int
    private let unsortedCount: Int
    /// How many apps are in a line if the icons are as large as usual.
    private let ownColumns: Int
    private let unsortedColumns: Int
    private let isBeside: Bool

    /// - Parameters:
    ///   - smallestScale: The size of the icons that always has to be possible.
    ///   - grid: The tiles for a size of the icons.
    ///   - titleWidth: How wide the title of the row is for a size of the icons.
    init(
        row: SwitcherCollectionRow?,
        maxWidth: CGFloat,
        smallestScale: CGFloat,
        grid: (CGFloat) -> SwitcherTileGrid,
        titleWidth: (CGFloat) -> CGFloat
    ) {
        ownCount = max(row?.items.count ?? 1, 1)
        unsortedCount = row?.unsortedItems.count ?? 0
        let scale = max(smallestScale, 1), usual = grid(1), large = grid(scale)
        let line = max(large.width(columns: ownCount) + Self.margin, titleWidth(scale)) + Self.gap * scale +
            Self.groupWidth(columns: unsortedCount, scale: scale, grid: large)
        isBeside = unsortedCount > 0 && line <= maxWidth
        ownColumns = min(ownCount, usual.columns(in: maxWidth - Self.margin))
        unsortedColumns = min(unsortedCount, usual.columns(in: maxWidth - Self.margin - 2 * Self.padding))
    }

    private static func groupWidth(columns: Int, scale: CGFloat, grid: SwitcherTileGrid) -> CGFloat {
        columns > 0 ? grid.width(columns: columns) + margin + 2 * padding * scale : 0
    }

    /// What the row needs. A title that is too long gets shorter, unless something is beside it.
    func width(scale: CGFloat, grid: SwitcherTileGrid, titleWidth: CGFloat) -> (needed: CGFloat, wanted: CGFloat) {
        let icons = grid.width(columns: ownColumns) + Self.margin
        let group = Self.groupWidth(columns: unsortedColumns, scale: scale, grid: grid)
        if isBeside {
            let line = max(icons, titleWidth) + Self.gap * scale + group
            return (line, line)
        }
        let needed = max(icons, group)
        return (needed, max(needed, titleWidth))
    }

    /// - Parameter width: The space for all rows.
    func placement(
        in width: CGFloat,
        scale: CGFloat,
        grid: SwitcherTileGrid,
        titleWidth: CGFloat
    ) -> SwitcherUnsortedPlacement? {
        guard unsortedCount > 0 else {
            return nil
        }
        let space = groupSpace(in: width, scale: scale)
        let columns = isBeside ? unsortedCount : min(unsortedCount, grid.columns(in: space))
        return SwitcherUnsortedPlacement(
            isBeside: isBeside,
            ownWidth: isBeside ? max(grid.width(columns: ownCount) + Self.margin, titleWidth) : width,
            groupWidth: Self.groupWidth(columns: columns, scale: scale, grid: grid),
            iconsHeight: isBeside ? grid.itemSize.height : grid.height(items: unsortedCount, in: space),
            gap: isBeside ? Self.gap * scale : SwitcherRowsCanvasView.rowSpacing,
            padding: Self.padding * scale
        )
    }

    /// Height of everything with its titles.
    func height(in width: CGFloat, scale: CGFloat, grid: SwitcherTileGrid, titleHeight: CGFloat) -> CGFloat {
        let title = titleHeight + SwitcherRowContainerView.titleToFlowSpacing
        if isBeside {
            return title + grid.itemSize.height
        }
        let own = title + grid.height(items: ownCount, in: width)
        guard unsortedCount > 0 else {
            return own
        }
        let icons = grid.height(items: unsortedCount, in: groupSpace(in: width, scale: scale))
        return own + SwitcherRowsCanvasView.rowSpacing + title + icons
    }

    /// The most that the icons of a group below the others can have.
    private func groupSpace(in width: CGFloat, scale: CGFloat) -> CGFloat {
        width - 2 * Self.padding * scale - Self.margin
    }
}
