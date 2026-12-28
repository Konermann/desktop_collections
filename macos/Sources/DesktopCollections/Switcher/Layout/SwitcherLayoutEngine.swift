import AppKit
import Foundation

struct SwitcherLayoutMetrics {
    /// Space around the rows, between two of them, and between a title and its icons. The last one is how thick the
    /// lines between equal apps are.
    struct Spacing {
        var edge: CGFloat = 18
        var rows: CGFloat = 10
        var title: CGFloat = 5
        var line: CGFloat = 2.5
    }

    var panelWidth: CGFloat
    var panelHeight: CGFloat
    var iconRowWidth: CGFloat
    var iconColumns: Int
    var currentAppearance: SwitcherRowAppearance
    var neighborAppearance: SwitcherRowAppearance
    var spacing = Spacing()
}

struct SwitcherRowAppearance {
    var itemSize: NSSize
    var imageSize: CGFloat
    var titleFont: NSFont
    var appNameFont: NSFont
    var appNameLabelWidth: CGFloat
    var placementFontSize: CGFloat
    var placementLabelWidth: CGFloat
    var horizontalSpacing: CGFloat
    var verticalSpacing: CGFloat
    var contentSpacing: CGFloat
    /// Space kept free between the edge of the tile and its content.
    var tilePadding: CGFloat = 5
    /// How far the border of a tile is from its edge.
    var borderInset: CGFloat = 3
    var cornerRadius: CGFloat = 12
    /// Whether it is the small switcher in the settings.
    var isSmall = false
    /// How visible a row is that is not the current one.
    var dimmed: CGFloat = 0.36
    /// Whether the name and a note are below the icon, and a number beside it.
    var hasLabels = true
    /// A long note continues on another line.
    var noteLineLimit = 2
    /// For the words in a row without apps.
    var messageFontSize: CGFloat = 11

    var noteFont: NSFont {
        .systemFont(ofSize: placementFontSize, weight: .semibold)
    }

    var grid: SwitcherTileGrid {
        SwitcherTileGrid(itemSize: itemSize, horizontalSpacing: horizontalSpacing, verticalSpacing: verticalSpacing)
    }

    var titleHeight: CGFloat {
        ceil(titleFont.ascender - titleFont.descender + (isSmall ? 1 : 4))
    }

    func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + (isSmall ? 0 : 2))
    }

    /// Height below the icon for the app name and a note.
    func textHeight(noteHeight: CGFloat) -> CGFloat {
        guard hasLabels else {
            return 0
        }
        return contentSpacing + lineHeight(appNameFont) + (noteHeight > 0 ? contentSpacing + noteHeight : 0)
    }

    /// Icons enlarged by usage give way to the labels, so text never crosses the tile border. Whole points keep the
    /// edges of an icon sharp.
    func iconSize(wanted: CGFloat, tileHeight: CGFloat, textHeight: CGFloat) -> CGFloat {
        min(wanted.rounded(), max(0, floor(tileHeight - tilePadding * 2 - textHeight)))
    }
}

struct SwitcherLayoutRow {
    var row: SwitcherCollectionRow
    var role: String
}

/// The rules are the same as on Linux, and both apps are tested with `shared/fixtures/switcher-layout-cases.json`.
struct SwitcherLayoutEngine {
    /// Unscaled tile heights. They hold an icon at the default usage maximum plus the app name and
    /// a two-line placement note.
    static let currentTileHeight: CGFloat = 138
    static let neighborTileHeight: CGFloat = 88
    /// Rounding must never push the last icon into the next line.
    private static let margin: CGFloat = 2

    var visibleFrame: NSRect
    var displayedRows: [SwitcherLayoutRow]
    var selectedRowID: UUID?
    var orderedDisplayIDs: [String]
    var desktopNames: [String: String] = [:]
    var titleOverridesByRowID: [UUID: String] = [:]
    var fitsIconSizesToAvailableSpace = true
    var fitToSpaceIconSizeRange = SwitcherIconSizeRange.defaultFitToSpace
    var usageIconSizeRange = SwitcherIconSizeRange.defaultUsage

    func metrics() -> SwitcherLayoutMetrics {
        let maxPanelWidth = max(280, visibleFrame.width - 80)
        let maxPanelHeight = max(170, visibleFrame.height - 80)
        let maxWidth = max(224, maxPanelWidth - 56)
        let usage = CGFloat(usageIconSizeRange.normalized(for: .usage).maximum)
        let fitRange = fitToSpaceIconSizeRange.normalized(for: .fitToSpace)
        let spacing = SwitcherLayoutMetrics.Spacing()
        let usual = Self.rowAppearance(isCurrent: true, maximumIconScale: usage)
        let neighbor = Self.rowAppearance(isCurrent: false, maximumIconScale: usage)
        let currentRow = displayedRows.first { isSelectedRow($0.row) }?.row
        let neighborRows = displayedRows.map(\.row).filter { !isSelectedRow($0) }

        // Measuring a title again for every size would take too long.
        let usualTitleWidth = currentRow.map { titleWidth(for: $0, appearance: usual) } ?? 0
        let usualTitleSpan = usual.titleFont.ascender - usual.titleFont.descender
        func currentTitleWidth(_ scale: CGFloat) -> CGFloat {
            min(maxWidth, ceil(usualTitleWidth * scale))
        }
        func currentGrid(_ scale: CGFloat) -> SwitcherTileGrid {
            Self.currentGrid(scale: scale, maximumIconScale: usage)
        }
        let count = max(currentRow?.items.count ?? 1, 1)
        /// As many as in a line of icons with the usual size.
        let columns = min(count, usual.grid.columns(in: maxWidth - Self.margin))

        let neighborsWidth = neighborRows.map { row -> CGFloat in
            let columns = min(max(row.items.count, 1), neighbor.grid.columns(in: maxWidth))
            let icons = neighbor.grid.width(columns: columns) + Self.margin
            return min(maxWidth, max(icons, titleWidth(for: row, appearance: neighbor)))
        }.max() ?? 0
        /// The space for the icons of all rows.
        func width(_ currentWidth: CGFloat) -> CGFloat {
            max(224, min(maxWidth, max(currentWidth, neighborsWidth)))
        }
        func panelHeight(_ currentHeight: CGFloat, in width: CGFloat) -> CGFloat {
            let title = neighbor.titleHeight + spacing.title
            let neighbors = neighborRows.map { title + neighbor.grid.height(items: $0.items.count, in: width) }
            let between = CGFloat(max(displayedRows.count - 1, 0)) * spacing.rows
            return neighbors.reduce(currentHeight, +) + between + 2 * spacing.edge
        }
        func currentHeight(in width: CGFloat, grid: SwitcherTileGrid, titleHeight: CGFloat) -> CGFloat {
            titleHeight + spacing.title + grid.height(items: count, in: width)
        }
        func fits(_ scale: CGFloat) -> Bool {
            let grid = currentGrid(scale)
            let icons = grid.width(columns: columns) + Self.margin
            guard icons <= maxWidth else {
                return false
            }
            let width = width(max(icons, currentTitleWidth(scale)))
            let titleHeight = ceil(usualTitleSpan * scale + 4)
            let height = currentHeight(in: width, grid: grid, titleHeight: titleHeight)
            return panelHeight(height, in: width) + Self.margin <= maxPanelHeight
        }

        let isFitting = fitsIconSizesToAvailableSpace && currentRow != nil
        let scale = isFitting ? Self.largest(from: fitRange.minimum, to: fitRange.maximum, where: fits) : 1
        let appearance = Self.rowAppearance(isCurrent: true, scale: scale, maximumIconScale: usage)
        let grid = appearance.grid
        let ownWidth = currentRow.map { row in
            max(grid.width(columns: columns) + Self.margin, titleWidth(for: row, appearance: appearance))
        }
        let rowWidth = width(ownWidth ?? 0)
        let height = currentRow == nil ? 0 :
            currentHeight(in: rowWidth, grid: grid, titleHeight: appearance.titleHeight)
        return SwitcherLayoutMetrics(
            panelWidth: min(max(rowWidth + 56, 280), maxPanelWidth),
            panelHeight: min(max(panelHeight(height, in: rowWidth), 170), maxPanelHeight),
            iconRowWidth: rowWidth,
            iconColumns: grid.columns(in: rowWidth),
            currentAppearance: appearance,
            neighborAppearance: neighbor,
            spacing: spacing
        )
    }

    /// The largest number that fits, or the smallest one if none does.
    static func largest(from low: Double, to high: Double, where fits: (CGFloat) -> Bool) -> CGFloat {
        var low = CGFloat(low), high = CGFloat(high)
        guard fits(low) else {
            return low
        }
        for _ in 0..<18 {
            let candidate = (low + high) / 2
            if fits(candidate) {
                low = candidate
            } else {
                high = candidate
            }
        }
        return low
    }

    func isSelectedRow(_ row: SwitcherCollectionRow) -> Bool {
        row.configuration.id == selectedRowID
    }

    private static let titleWidthCacheLock = NSLock()
    private static var titleWidthCache: [TitleWidthCacheKey: CGFloat] = [:]
    private static let maximumTitleWidthCacheEntries = 512

    private struct TitleWidthCacheKey: Hashable {
        var title: String
        var fontName: String
        var pointSizeTenths: Int
    }

    func titleWidth(for row: SwitcherCollectionRow, appearance: SwitcherRowAppearance) -> CGFloat {
        let title = titleOverridesByRowID[row.configuration.id] ??
            Self.collectionTitleText(
                for: row,
                orderedDisplayIDs: orderedDisplayIDs,
                desktopNames: desktopNames
            )
        let key = TitleWidthCacheKey(
            title: title,
            fontName: appearance.titleFont.fontName,
            pointSizeTenths: Int((appearance.titleFont.pointSize * 10).rounded())
        )
        Self.titleWidthCacheLock.lock()
        if let cached = Self.titleWidthCache[key] {
            Self.titleWidthCacheLock.unlock()
            return cached
        }
        Self.titleWidthCacheLock.unlock()

        let measured = ceil((title as NSString).size(withAttributes: [.font: appearance.titleFont]).width)
        Self.titleWidthCacheLock.lock()
        if Self.titleWidthCache.count >= Self.maximumTitleWidthCacheEntries {
            Self.titleWidthCache.removeAll(keepingCapacity: true)
        }
        Self.titleWidthCache[key] = measured
        Self.titleWidthCacheLock.unlock()
        return measured
    }

    static func currentGrid(scale: CGFloat, maximumIconScale: CGFloat) -> SwitcherTileGrid {
        let overflow = 64 * scale * max(0, maximumIconScale - 1.30)
        return SwitcherTileGrid(
            itemSize: NSSize(width: 112 * scale + overflow, height: currentTileHeight * scale + overflow),
            horizontalSpacing: 14 * scale,
            verticalSpacing: 8 * scale
        )
    }

    static func rowAppearance(
        isCurrent: Bool,
        scale: CGFloat = 1,
        maximumIconScale: CGFloat = 1.30
    ) -> SwitcherRowAppearance {
        if isCurrent {
            let grid = currentGrid(scale: scale, maximumIconScale: maximumIconScale)
            let textScale = min(max(scale, 0.85), 1.4)
            return SwitcherRowAppearance(
                itemSize: grid.itemSize,
                imageSize: 64 * scale,
                titleFont: .systemFont(ofSize: 15 * scale, weight: .semibold),
                appNameFont: .systemFont(ofSize: 11 * textScale, weight: .medium),
                appNameLabelWidth: 104 * scale,
                placementFontSize: 9 * textScale,
                placementLabelWidth: 104 * scale,
                horizontalSpacing: grid.horizontalSpacing,
                verticalSpacing: grid.verticalSpacing,
                contentSpacing: 4 * scale
            )
        }

        let neighborIconOverflow = 37 * max(0, maximumIconScale - 1.30)
        return SwitcherRowAppearance(
            itemSize: NSSize(
                width: 68 + neighborIconOverflow,
                height: neighborTileHeight + neighborIconOverflow
            ),
            imageSize: 37,
            titleFont: .systemFont(ofSize: 12, weight: .medium),
            appNameFont: .systemFont(ofSize: 8, weight: .medium),
            appNameLabelWidth: 62,
            placementFontSize: 7,
            placementLabelWidth: 62,
            horizontalSpacing: 8,
            verticalSpacing: 5,
            contentSpacing: 2
        )
    }

    static func collectionTitleText(
        for row: SwitcherCollectionRow,
        orderedDisplayIDs: [String],
        desktopNames: [String: String] = [:]
    ) -> String {
        guard row.isCollection else {
            return row.configuration.name
        }

        let collectionNumber = row.configurationIndex + 1
        let desktopText = desktopText(
            for: row.configuration,
            orderedDisplayIDs: orderedDisplayIDs,
            desktopNames: desktopNames
        )
        guard !desktopText.isEmpty else {
            return "\(row.configuration.name) – \(collectionNumber)"
        }
        return "\(row.configuration.name) – \(collectionNumber) – \(desktopText)"
    }

    static func desktopText(
        for configuration: DesktopConfiguration,
        orderedDisplayIDs: [String],
        desktopNames: [String: String] = [:]
    ) -> String {
        let desktopNumbers = orderedDisplayIDs
            .compactMap { configuration.assignments[$0] }

        let orderedNumbers = desktopNumbers.isEmpty ?
            configuration.assignments.values.sorted() :
            desktopNumbers

        return orderedNumbers
            .map { desktopNumber in
                WorkspaceNameFormatter.desktopLabel(
                    number: desktopNumber,
                    customName: desktopNames[String(desktopNumber)]
                )
            }
            .joined(separator: " ")
    }
}
