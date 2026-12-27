import AppKit
import Foundation

struct SwitcherLayoutMetrics {
    var panelWidth: CGFloat
    var panelHeight: CGFloat
    var iconRowWidth: CGFloat
    var iconColumns: Int
    var currentAppearance: SwitcherRowAppearance
    var neighborAppearance: SwitcherRowAppearance
    var unsortedPlacement: SwitcherUnsortedPlacement?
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

    /// Space kept free between the tile border and its content.
    static let tilePadding: CGFloat = 5

    var noteFont: NSFont {
        .systemFont(ofSize: placementFontSize, weight: .semibold)
    }

    var grid: SwitcherTileGrid {
        SwitcherTileGrid(itemSize: itemSize, horizontalSpacing: horizontalSpacing, verticalSpacing: verticalSpacing)
    }

    var titleHeight: CGFloat {
        ceil(titleFont.ascender - titleFont.descender + 4)
    }

    static func lineHeight(_ font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + 2)
    }

    /// Height below the icon for the app name and a note.
    func textHeight(noteHeight: CGFloat) -> CGFloat {
        contentSpacing + Self.lineHeight(appNameFont) + (noteHeight > 0 ? contentSpacing + noteHeight : 0)
    }

    /// Icons enlarged by usage give way to the labels, so text never crosses the tile border.
    func iconSize(wanted: CGFloat, tileHeight: CGFloat, textHeight: CGFloat) -> CGFloat {
        min(wanted, max(0, floor(tileHeight - Self.tilePadding * 2 - textHeight)))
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
        let current = SwitcherCurrentRowLayout(
            row: currentRow,
            maxWidth: maxWidth,
            smallestScale: fitsIconSizesToAvailableSpace ? CGFloat(fitRange.minimum) : 1,
            grid: currentGrid,
            titleWidth: currentTitleWidth
        )

        let neighborsWidth = neighborRows.map { row -> CGFloat in
            let columns = min(max(row.items.count, 1), neighbor.grid.columns(in: maxWidth))
            let icons = neighbor.grid.width(columns: columns) + SwitcherCurrentRowLayout.margin
            return min(maxWidth, max(icons, titleWidth(for: row, appearance: neighbor)))
        }.max() ?? 0
        /// The space for the icons of all rows.
        func width(_ currentWidth: CGFloat) -> CGFloat {
            max(224, min(maxWidth, max(currentWidth, neighborsWidth)))
        }
        func panelHeight(_ currentHeight: CGFloat, in width: CGFloat) -> CGFloat {
            let title = neighbor.titleHeight + SwitcherRowContainerView.titleToFlowSpacing
            let neighbors = neighborRows.map { title + neighbor.grid.height(items: $0.items.count, in: width) }
            let spacing = CGFloat(max(displayedRows.count - 1, 0)) * SwitcherRowsCanvasView.rowSpacing
            return neighbors.reduce(currentHeight, +) + spacing + 2 * SwitcherRowsCanvasView.edgeInset
        }
        func fits(_ scale: CGFloat) -> Bool {
            let grid = currentGrid(scale)
            let own = current.width(scale: scale, grid: grid, titleWidth: currentTitleWidth(scale))
            guard own.needed <= maxWidth else {
                return false
            }
            let width = width(own.wanted)
            let titleHeight = ceil(usualTitleSpan * scale + 4)
            let height = current.height(in: width, scale: scale, grid: grid, titleHeight: titleHeight)
            return panelHeight(height, in: width) + SwitcherCurrentRowLayout.margin <= maxPanelHeight
        }

        let isFitting = fitsIconSizesToAvailableSpace && currentRow != nil
        let scale = isFitting ? Self.largest(from: fitRange.minimum, to: fitRange.maximum, where: fits) : 1
        let appearance = Self.rowAppearance(isCurrent: true, scale: scale, maximumIconScale: usage)
        let title = currentRow.map { min(maxWidth, titleWidth(for: $0, appearance: appearance)) } ?? 0
        let ownWidth = current.width(scale: scale, grid: appearance.grid, titleWidth: title).wanted
        let rowWidth = width(currentRow == nil ? 0 : ownWidth)
        let height = currentRow == nil ? 0 : current.height(
            in: rowWidth,
            scale: scale,
            grid: appearance.grid,
            titleHeight: appearance.titleHeight
        )
        let placement = current.placement(in: rowWidth, scale: scale, grid: appearance.grid, titleWidth: title)
        return SwitcherLayoutMetrics(
            panelWidth: min(max(rowWidth + 56, 280), maxPanelWidth),
            panelHeight: min(max(panelHeight(height, in: rowWidth), 170), maxPanelHeight),
            iconRowWidth: rowWidth,
            iconColumns: appearance.grid.columns(in: placement?.ownWidth ?? rowWidth),
            currentAppearance: appearance,
            neighborAppearance: neighbor,
            unsortedPlacement: placement
        )
    }

    /// The largest number that fits, or the smallest one if none does.
    private static func largest(from low: Double, to high: Double, where fits: (CGFloat) -> Bool) -> CGFloat {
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
        if row.isEverywhereRow {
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
