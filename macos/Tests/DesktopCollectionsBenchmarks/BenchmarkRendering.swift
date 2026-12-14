import AppKit
import Foundation

final class BenchmarkRendererHarness {
    let renderer = SwitcherRenderer()
    private var placementFontCache: [Int: NSFont] = [:]
    private var badgeFontCache: [Int: NSFont] = [:]

    init() {
        renderer.buildPanelIfNeeded(onScroll: { _ in }, onCancel: {}, onMouseMoved: { _ in })
    }

    func render(
        fixture: BenchmarkFixture,
        rows: [(row: SwitcherCollectionRow, role: String)],
        activeRowID: UUID,
        selectedRowIdx: Int,
        selectedItemIdx: Int,
        metrics: SwitcherLayoutMetrics,
        scalesByRow: [[CGFloat]]
    ) {
        guard let panel = renderer.panel,
              renderer.rowsCanvas != nil else {
            return
        }
        renderer.beginRenderPass()

        for (rowOffset, displayedRow) in rows.enumerated() {
            guard let rowView = renderer.dequeueRowView(at: rowOffset) else { continue }
            let row = displayedRow.row
            let isCurrent = row.configuration.id == activeRowID
            let appearance = isCurrent ? metrics.currentAppearance : metrics.neighborAppearance
            let titleText = SwitcherLayoutEngine.collectionTitleText(
                for: row,
                orderedDisplayIDs: fixture.displays.map(\.id),
                desktopNames: fixture.desktopNames
            )
            let titleHeight = ceil(appearance.titleFont.ascender - appearance.titleFont.descender + 4)
            let flowHeight = SwitcherLayoutEngine.iconFlowHeight(
                itemCount: max(row.items.count, 1),
                width: metrics.iconRowWidth,
                appearance: appearance
            )

            rowView.titleHeight = titleHeight
            rowView.iconRowWidth = metrics.iconRowWidth
            rowView.iconFlowHeight = flowHeight
            rowView.iconFlow.itemSize = appearance.itemSize
            rowView.iconFlow.horizontalSpacing = appearance.horizontalSpacing
            rowView.iconFlow.verticalSpacing = appearance.verticalSpacing
            rowView.iconFlow.preferredWidth = metrics.iconRowWidth

            renderer.configureTitleOverlay(
                at: rowOffset,
                text: titleText,
                attributedTitle: NSAttributedString(
                    string: titleText,
                    attributes: [.font: appearance.titleFont, .foregroundColor: NSColor.labelColor]
                ),
                fontSize: appearance.titleFont.pointSize,
                isCurrent: isCurrent,
                onClick: isCurrent ? nil : {}
            )

            var rowIconViews: [SwitcherIconView] = []
            rowIconViews.reserveCapacity(row.items.count)
            let scales = scalesByRow[rowOffset]
            for (itemIdx, item) in row.items.enumerated() {
                let isSelected = isCurrent && itemIdx == selectedItemIdx
                let isMisplaced = itemIdx == 2 && !row.isEverywhereRow
                let showsOpenWindowAccent = row.isEverywhereRow && itemIdx < 2
                let tileAlpha: CGFloat = row.isEverywhereRow ? (itemIdx < 2 ? 1 : 0.76) : (isCurrent ? 1 : 0.36)
                let tile = rowView.iconFlow.dequeueTile(at: itemIdx)
                tile.configure(SwitcherIconTileConfiguration(
                    name: item.name,
                    image: fixture.iconsByID[item.id],
                    imageAlpha: 1,
                    imageSize: appearance.imageSize * scales[itemIdx],
                    placementNote: isMisplaced ? "On M1 D1" : "Running",
                    placementFont: cachedPlacementFont(size: appearance.placementFontSize, bold: isMisplaced),
                    placementColor: isMisplaced ? .systemRed : .secondaryLabelColor,
                    placementMaxLines: 1,
                    badgeText: (isCurrent && itemIdx < 10) ? String((itemIdx + 1) % 10) : nil,
                    badgeFont: cachedBadgeFont(size: max(8, appearance.placementFontSize - 0.5)),
                    tileAlpha: tileAlpha,
                    isSelected: isSelected,
                    isMisplaced: isMisplaced,
                    showsGreenAccent: false,
                    showsEverywhereOpenWindowAccent: showsOpenWindowAccent,
                    toolTip: "\(item.name)\nRunning on M1 D2",
                    accessibilityLabel: "\(item.name), Running",
                    appearance: appearance,
                    onClick: nil,
                    onHover: nil,
                    onMouseMoved: nil
                ))
                rowIconViews.append(tile)
            }
            rowView.iconFlow.finishTilePass(
                activeCount: row.items.count,
                emptyMessage: row.items.isEmpty ? "No apps" : nil,
                isCurrentRow: isCurrent
            )
            renderer.renderedIconViewsByRowIndex[rowOffset] = rowIconViews
        }

        renderer.highlightedRowIndex = selectedRowIdx
        renderer.highlightedItemIndex = selectedItemIdx
        if panel.frame != fixture.visibleFrame {
            panel.setFrame(fixture.visibleFrame, display: false)
        }
        renderer.endRenderPass(metrics: metrics)
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    private func cachedPlacementFont(size: CGFloat, bold: Bool) -> NSFont {
        let key = Int((size * 10).rounded()) * 2 + (bold ? 1 : 0)
        if let font = placementFontCache[key] { return font }
        let font = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .medium)
        placementFontCache[key] = font
        return font
    }

    private func cachedBadgeFont(size: CGFloat) -> NSFont {
        let key = Int((size * 10).rounded())
        if let font = badgeFontCache[key] { return font }
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        badgeFontCache[key] = font
        return font
    }
}
