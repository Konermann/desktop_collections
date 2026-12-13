import AppKit
import Foundation

struct SwitcherLayoutMetrics {
    var panelWidth: CGFloat
    var panelHeight: CGFloat
    var iconRowWidth: CGFloat
    var iconColumns: Int
    var currentAppearance: SwitcherRowAppearance
    var neighborAppearance: SwitcherRowAppearance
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
}

struct SwitcherLayoutRow {
    var row: SwitcherCollectionRow
    var role: String
}

struct SwitcherLayoutEngine {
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
        let maxAvailableWidth = max(280, visibleFrame.width - 80)
        let maxPanelHeight = max(170, visibleFrame.height - 80)
        let maxContentWidth = max(224, maxAvailableWidth - 56)
        let safetyMargin: CGFloat = 2
        let maximumUsageScale = CGFloat(usageIconSizeRange.normalized(for: .usage).maximum)
        let baseCurrentAppearance = Self.rowAppearance(
            isCurrent: true,
            maximumIconScale: maximumUsageScale
        )
        let currentRow = displayedRows.first(where: { isSelectedRow($0.row) })?.row
        let currentItemCount = max(currentRow?.items.count ?? 1, 1)
        let baseColumnsThatFit = Self.iconColumnCount(
            for: max(baseCurrentAppearance.itemSize.width, maxContentWidth - safetyMargin),
            appearance: baseCurrentAppearance
        )
        let targetCurrentColumns = min(currentItemCount, max(1, baseColumnsThatFit))
        let currentScale = currentRowScale(
            maxContentWidth: maxContentWidth,
            maxPanelHeight: maxPanelHeight,
            targetColumns: targetCurrentColumns
        )
        let currentAppearance = Self.rowAppearance(
            isCurrent: true,
            scale: currentScale,
            maximumIconScale: maximumUsageScale
        )
        let neighborAppearance = Self.rowAppearance(
            isCurrent: false,
            maximumIconScale: maximumUsageScale
        )

        let rowContentWidths = displayedRows.map { rowInfo -> CGFloat in
            let isCurrentRow = isSelectedRow(rowInfo.row)
            let appearance = isCurrentRow ? currentAppearance : neighborAppearance
            let iconWidth = isCurrentRow ?
                Self.iconWidth(columns: targetCurrentColumns, appearance: currentAppearance) :
                Self.iconRowWidth(
                    itemCount: max(rowInfo.row.items.count, 1),
                    maxContentWidth: maxContentWidth,
                    appearance: appearance
                )
            let titleWidth = min(maxContentWidth, titleWidth(for: rowInfo.row, appearance: appearance))
            return min(maxContentWidth, max(iconWidth + safetyMargin, titleWidth))
        }
        let iconRowWidth = max(224, min(maxContentWidth, rowContentWidths.max() ?? 224))
        let iconColumns = Self.iconColumnCount(for: iconRowWidth, appearance: currentAppearance)
        let panelWidth = min(max(iconRowWidth + 56, 280), maxAvailableWidth)

        let rowHeights = displayedRows.map { rowInfo -> CGFloat in
            let appearance = isSelectedRow(rowInfo.row) ? currentAppearance : neighborAppearance
            return Self.rowHeight(
                itemCount: max(rowInfo.row.items.count, 1),
                width: iconRowWidth,
                appearance: appearance
            )
        }
        let rowsHeight = rowHeights.reduce(0, +)
        let interRowSpacing = CGFloat(max(displayedRows.count - 1, 0)) * 10
        let panelHeight = min(max(rowsHeight + interRowSpacing + 36, 170), maxPanelHeight)

        return SwitcherLayoutMetrics(
            panelWidth: panelWidth,
            panelHeight: panelHeight,
            iconRowWidth: iconRowWidth,
            iconColumns: iconColumns,
            currentAppearance: currentAppearance,
            neighborAppearance: neighborAppearance
        )
    }

    func currentRowScale(maxContentWidth: CGFloat, maxPanelHeight: CGFloat, targetColumns: Int) -> CGFloat {
        guard fitsIconSizesToAvailableSpace,
              displayedRows.contains(where: { isSelectedRow($0.row) }) else {
            return 1
        }

        let maximumUsageScale = CGFloat(usageIconSizeRange.normalized(for: .usage).maximum)
        let neighborAppearance = Self.rowAppearance(
            isCurrent: false,
            maximumIconScale: maximumUsageScale
        )
        let safetyMargin: CGFloat = 2

        func isValidScale(_ scale: CGFloat) -> Bool {
            let currentAppearance = Self.rowAppearance(
                isCurrent: true,
                scale: scale,
                maximumIconScale: maximumUsageScale
            )
            let currentIconWidth = Self.iconWidth(columns: targetColumns, appearance: currentAppearance)
            guard currentIconWidth + safetyMargin <= maxContentWidth else {
                return false
            }

            let rowContentWidths = displayedRows.map { rowInfo -> CGFloat in
                let isCurrentRow = isSelectedRow(rowInfo.row)
                let appearance = isCurrentRow ? currentAppearance : neighborAppearance
                let iconWidth = isCurrentRow ?
                    currentIconWidth :
                    Self.iconRowWidth(
                        itemCount: max(rowInfo.row.items.count, 1),
                        maxContentWidth: maxContentWidth,
                        appearance: appearance
                    )
                let titleWidth = min(maxContentWidth, titleWidth(for: rowInfo.row, appearance: appearance))
                return min(maxContentWidth, max(iconWidth + safetyMargin, titleWidth))
            }
            let sharedWidth = max(224, min(maxContentWidth, rowContentWidths.max() ?? 224))
            let rowsHeight = displayedRows
                .map { rowInfo -> CGFloat in
                    let appearance = isSelectedRow(rowInfo.row) ? currentAppearance : neighborAppearance
                    return Self.rowHeight(
                        itemCount: max(rowInfo.row.items.count, 1),
                        width: sharedWidth,
                        appearance: appearance
                    )
                }
                .reduce(0, +)
            let interRowSpacing = CGFloat(max(displayedRows.count - 1, 0)) * 10
            return rowsHeight + interRowSpacing + 36 + safetyMargin <= maxPanelHeight
        }

        let normalizedRange = fitToSpaceIconSizeRange.normalized(for: .fitToSpace)
        var low = CGFloat(normalizedRange.minimum)
        var high = CGFloat(normalizedRange.maximum)
        guard isValidScale(low) else {
            return low
        }

        for _ in 0..<18 {
            let candidate = (low + high) / 2
            if isValidScale(candidate) {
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

    func titleWidth(for row: SwitcherCollectionRow, appearance: SwitcherRowAppearance) -> CGFloat {
        let title = titleOverridesByRowID[row.configuration.id] ??
            Self.collectionTitleText(
                for: row,
                orderedDisplayIDs: orderedDisplayIDs,
                desktopNames: desktopNames
            )
        return ceil((title as NSString).size(withAttributes: [.font: appearance.titleFont]).width)
    }

    static func rowAppearance(
        isCurrent: Bool,
        scale: CGFloat = 1,
        maximumIconScale: CGFloat = 1.30
    ) -> SwitcherRowAppearance {
        let overflowScale = max(0, maximumIconScale - 1.30)
        if isCurrent {
            let imageSize = 64 * scale
            let iconOverflow = imageSize * overflowScale
            return SwitcherRowAppearance(
                itemSize: NSSize(
                    width: 112 * scale + iconOverflow,
                    height: 126 * scale + iconOverflow
                ),
                imageSize: imageSize,
                titleFont: .systemFont(ofSize: 15 * scale, weight: .semibold),
                appNameFont: .systemFont(ofSize: 11, weight: .medium),
                appNameLabelWidth: 104 * scale,
                placementFontSize: 9 * scale,
                placementLabelWidth: 104 * scale,
                horizontalSpacing: 14 * scale,
                verticalSpacing: 8 * scale,
                contentSpacing: 4 * scale
            )
        }

        let neighborIconOverflow = 37 * overflowScale
        return SwitcherRowAppearance(
            itemSize: NSSize(
                width: 68 + neighborIconOverflow,
                height: 78 + neighborIconOverflow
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

    static func iconColumnCount(for width: CGFloat, appearance: SwitcherRowAppearance) -> Int {
        let effectiveWidth = max(width, appearance.itemSize.width)
        return max(1, Int((effectiveWidth + appearance.horizontalSpacing) / (appearance.itemSize.width + appearance.horizontalSpacing)))
    }

    static func iconWidth(columns: Int, appearance: SwitcherRowAppearance) -> CGFloat {
        let columnCount = max(columns, 1)
        return CGFloat(columnCount) * appearance.itemSize.width +
            CGFloat(max(columnCount - 1, 0)) * appearance.horizontalSpacing
    }

    static func iconRowWidth(itemCount: Int, maxContentWidth: CGFloat, appearance: SwitcherRowAppearance) -> CGFloat {
        let usableWidth = max(appearance.itemSize.width, maxContentWidth)
        let columns = min(max(itemCount, 1), iconColumnCount(for: usableWidth, appearance: appearance))
        return iconWidth(columns: columns, appearance: appearance)
    }

    static func iconFlowHeight(itemCount: Int, width: CGFloat, appearance: SwitcherRowAppearance) -> CGFloat {
        let columns = iconColumnCount(for: width, appearance: appearance)
        let rows = Int(ceil(Double(max(itemCount, 1)) / Double(columns)))
        return CGFloat(rows) * appearance.itemSize.height +
            CGFloat(max(rows - 1, 0)) * appearance.verticalSpacing
    }

    static func rowHeight(itemCount: Int, width: CGFloat, appearance: SwitcherRowAppearance) -> CGFloat {
        let iconHeight = iconFlowHeight(
            itemCount: max(itemCount, 1),
            width: width,
            appearance: appearance
        )
        let titleHeight = ceil(appearance.titleFont.ascender - appearance.titleFont.descender + 4)
        return titleHeight + iconHeight + 5
    }
}
