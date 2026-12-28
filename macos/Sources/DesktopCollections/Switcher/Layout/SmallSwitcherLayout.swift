import AppKit

/// The sizes of the small switcher in the settings.
///
/// Everything gets smaller by the same factor, except for the texts, because nobody could read them any more. So the
/// rows around the current one only show their icons, and names are left out where they have no room. The rules are
/// the same as on Linux, and both apps are tested with `shared/fixtures/switcher-layout-cases.json`.
extension SwitcherLayoutEngine {
    private enum Small {
        /// Fonts do not get smaller than this. The title of the current row stands out.
        static let font: CGFloat = 9
        static let currentTitle: CGFloat = 12
        /// Tiles are as wide as most names if there is room, and have no names if they would be narrower than this.
        static let tileWidth: ClosedRange<CGFloat> = 56...100
        /// Names are not worth it if the icons get smaller than this because of them.
        static let smallestIcon: CGFloat = 24
        static let smallestNeighborIcon: CGFloat = 12
        /// Instead of 37, because there are no names below these icons.
        static let neighborIcon: CGFloat = 44
        static let padding: CGFloat = 3
        static let neighborPadding: CGFloat = 2
        static let dimmed: CGFloat = 0.5
    }

    /// - Parameter room: The space for the picture.
    func smallMetrics(in room: NSSize) -> SwitcherLayoutMetrics {
        let full = metrics()
        let withNames = largestSmallMetrics(of: full, in: room, hasLabels: true)
        let (current, neighbor) = (withNames.currentAppearance, withNames.neighborAppearance)
        if current.imageSize >= Small.smallestIcon, current.itemSize.width >= Small.tileWidth.lowerBound,
           neighbor.imageSize >= Small.smallestNeighborIcon || displayedRows.count == 1 {
            return withNames
        }
        return largestSmallMetrics(of: full, in: room, hasLabels: false)
    }

    private func largestSmallMetrics(
        of full: SwitcherLayoutMetrics,
        in room: NSSize,
        hasLabels: Bool
    ) -> SwitcherLayoutMetrics {
        let factor = Self.largest(from: 0.05, to: 1) { factor in
            let metrics = smallMetrics(of: full, in: room, factor: factor, hasLabels: hasLabels)
            return metrics.panelHeight <= room.height && metrics.iconRowWidth <= room.width
        }
        return smallMetrics(of: full, in: room, factor: factor, hasLabels: hasLabels)
    }

    /// - Parameter factor: How large the icons are, compared to the switcher on the display.
    private func smallMetrics(
        of full: SwitcherLayoutMetrics,
        in room: NSSize,
        factor: CGFloat,
        hasLabels: Bool
    ) -> SwitcherLayoutMetrics {
        let largestIcon = max(1.3, CGFloat(usageIconSizeRange.normalized(for: .usage).maximum))
        let current = smallCurrentAppearance(of: full, in: room, factor, largestIcon, hasLabels: hasLabels)
        let neighbor = smallNeighborAppearance(factor, largestIcon)
        let spacing = SwitcherLayoutMetrics.Spacing(
            edge: 0,
            rows: max(5, floor(10 * factor)),
            title: max(1, floor(5 * factor)),
            line: max(1.25, 2.5 * factor)
        )
        let rows = displayedRows.map { row in
            let isCurrent = isSelectedRow(row.row)
            return (
                count: row.row.items.count,
                appearance: isCurrent ? current : neighbor,
                full: isCurrent ? full.currentAppearance : full.neighborAppearance
            )
        }
        // As many apps in a line as on the display.
        let width = rows.map { row in
            row.appearance.grid.width(columns: min(max(row.count, 1), row.full.grid.columns(in: full.iconRowWidth)))
        }.max() ?? 0
        let heights = rows.map { row in
            row.appearance.titleHeight + spacing.title + row.appearance.grid.height(items: row.count, in: width)
        }
        return SwitcherLayoutMetrics(
            panelWidth: room.width,
            panelHeight: heights.reduce(CGFloat(max(rows.count - 1, 0)) * spacing.rows, +),
            iconRowWidth: width,
            iconColumns: current.grid.columns(in: width),
            currentAppearance: current,
            neighborAppearance: neighbor,
            spacing: spacing
        )
    }

    private func smallCurrentAppearance(
        of full: SwitcherLayoutMetrics,
        in room: NSSize,
        _ factor: CGFloat,
        _ largestIcon: CGFloat,
        hasLabels: Bool
    ) -> SwitcherRowAppearance {
        let usual = full.currentAppearance
        let count = displayedRows.first { isSelectedRow($0.row) }?.row.items.count ?? 1
        let columns = CGFloat(min(max(count, 1), full.iconColumns))
        let gap = max(4, floor(usual.horizontalSpacing * factor))
        let nameFont = NSFont.systemFont(ofSize: max(Small.font, usual.appNameFont.pointSize * factor), weight: .medium)
        let tile = ceil(usual.imageSize * factor * largestIcon) + 2 * Small.padding
        var appearance = SwitcherRowAppearance(
            itemSize: NSSize(width: tile, height: tile),
            imageSize: usual.imageSize * factor,
            titleFont: .systemFont(ofSize: max(Small.currentTitle, usual.titleFont.pointSize * factor), weight: .semibold),
            appNameFont: nameFont,
            appNameLabelWidth: tile,
            placementFontSize: max(Small.font, usual.placementFontSize * factor),
            placementLabelWidth: tile,
            horizontalSpacing: gap,
            verticalSpacing: max(4, floor(usual.verticalSpacing * factor)),
            contentSpacing: max(1, floor(usual.contentSpacing * factor)),
            tilePadding: Small.padding,
            borderInset: 0,
            cornerRadius: max(7, 12 * factor),
            isSmall: true,
            hasLabels: hasLabels,
            noteLineLimit: 1,
            messageFontSize: nameFont.pointSize
        )
        if hasLabels {
            let room = floor((room.width + gap) / columns) - gap
            let width = max(floor(usual.itemSize.width * factor), min(room, Small.tileWidth.upperBound))
            appearance.itemSize.width = width
            appearance.itemSize.height += appearance.textHeight(noteHeight: appearance.lineHeight(appearance.noteFont))
            appearance.appNameLabelWidth = width - 4
            appearance.placementLabelWidth = width - 4
        }
        return appearance
    }

    private func smallNeighborAppearance(_ factor: CGFloat, _ largestIcon: CGFloat) -> SwitcherRowAppearance {
        let icon = Small.neighborIcon * factor
        let tile = ceil(icon * largestIcon) + 2 * Small.neighborPadding
        let font = NSFont.systemFont(ofSize: max(Small.font, 12 * factor), weight: .medium)
        return SwitcherRowAppearance(
            itemSize: NSSize(width: tile, height: tile),
            imageSize: icon,
            titleFont: font,
            appNameFont: font,
            appNameLabelWidth: 0,
            placementFontSize: font.pointSize,
            placementLabelWidth: 0,
            horizontalSpacing: max(3, floor(8 * factor)),
            verticalSpacing: 3,
            contentSpacing: 0,
            tilePadding: Small.neighborPadding,
            borderInset: 0,
            cornerRadius: max(6, 12 * factor),
            isSmall: true,
            dimmed: Small.dimmed,
            hasLabels: false,
            noteLineLimit: 0,
            messageFontSize: font.pointSize
        )
    }
}
