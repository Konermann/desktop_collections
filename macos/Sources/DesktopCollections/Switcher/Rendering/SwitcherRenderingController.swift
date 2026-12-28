import AppKit
import Foundation

final class SwitcherRenderingController {
    private struct RenderedSwitcherIcon {
        var key: String
        var view: SwitcherIconView
        var usesWindowPerCollection: Bool
    }

    private struct RenderedSwitcherRow {
        var isCurrent: Bool
        var isQuickAccess: Bool
        var rowIndex: Int
        var icons: [RenderedSwitcherIcon]
    }

    private unowned let app: AppCoordinator
    private lazy var iconViewFactory = SwitcherIconViewFactory(app: app)

    /// Area available to the panel. The screenshot generator sets this to draw for a display that
    /// is not attached.
    var visibleFrameOverride: NSRect?

    init(app: AppCoordinator) {
        self.app = app
    }

    func buildSwitcherPanelIfNeeded() {
        app.switcherCoordinator.renderer.buildPanelIfNeeded(
            onScroll: { [weak self] event in
                self?.app.switcherCoordinator.inputSelectionController.handleSwitcherScroll(event)
            },
            onCancel: { [weak self] in
                self?.app.switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: true)
            },
            onMouseMoved: { [weak self] event in
                self?.app.switcherCoordinator.inputSelectionController.recordSwitcherMouseMovement(event)
            }
        )
    }

    /// - Parameter preview: The views in the settings. Without them, the switcher itself shows the rows.
    func renderSwitcherItems(into preview: SwitcherRenderer? = nil) {
        let renderer = preview ?? app.switcherCoordinator.renderer
        guard renderer.rowsCanvas != nil else {
            return
        }

        renderer.beginRenderPass()
        app.switcherCoordinator.placementController.updateNames()
        let displayedRows = displayedSwitcherRows()
        let metrics = preview?.overlayView.map { small in
            layoutEngine(displayedRows: displayedRows).smallMetrics(in: small.frame.size)
        } ?? switcherLayoutMetrics(displayedRows: displayedRows)
        var rowIndexByConfigurationID: [UUID: Int] = [:]
        rowIndexByConfigurationID.reserveCapacity(app.switcherCoordinator.rows.count)
        for (idx, row) in app.switcherCoordinator.rows.enumerated() {
            rowIndexByConfigurationID[row.configuration.id] = idx
        }

        let scalesByRow = app.switcherCoordinator.usageController.scalesByRow(
            displayedRows.map(\.row.items)
        )
        let usageIconSizeRange = app.switcherCoordinator.optionsController.usageIconSizeRange

        var renderedRows: [RenderedSwitcherRow] = []
        renderedRows.reserveCapacity(displayedRows.count)
        for (slot, displayedRow) in displayedRows.enumerated() {
            guard let renderedRow = renderSwitcherRow(
                into: renderer,
                slot: slot,
                row: displayedRow.row,
                role: displayedRow.role,
                metrics: metrics,
                usageScales: scalesByRow[slot],
                usageIconSizeRange: usageIconSizeRange,
                rowIndexByConfigurationID: rowIndexByConfigurationID
            ) else {
                continue
            }
            renderedRows.append(renderedRow)
            renderer.renderedIconViewsByRowIndex[renderedRow.rowIndex] =
                renderedRow.icons.map(\.view)
        }

        renderer.highlightedRowIndex = app.switcherCoordinator.selectedCollectionIndex
        renderer.highlightedItemIndex = app.switcherCoordinator.selectedIndex
        renderer.endRenderPass(metrics: metrics)
        updateSwitcherConnectionLines(for: renderedRows, in: renderer)
    }

    func updateSelectedSwitcherItemHighlight() {
        let renderer = app.switcherCoordinator.renderer
        let targetRowIndex = app.switcherCoordinator.selectedCollectionIndex
        let targetItemIndex = app.switcherCoordinator.selectedIndex
        guard renderer.highlightedRowIndex == targetRowIndex,
              let rowIcons = renderer.renderedIconViewsByRowIndex[targetRowIndex],
              rowIcons.count == app.switcherCoordinator.items.count,
              rowIcons.indices.contains(targetItemIndex) else {
            renderSwitcherItems()
            return
        }

        if let previousItemIndex = renderer.highlightedItemIndex,
           rowIcons.indices.contains(previousItemIndex),
           previousItemIndex != targetItemIndex {
            rowIcons[previousItemIndex].isSelected = false
        }
        rowIcons[targetItemIndex].isSelected = true
        renderer.highlightedItemIndex = targetItemIndex
    }

    func displayedSwitcherRows() -> [(row: SwitcherCollectionRow, role: String)] {
        SwitcherRowDisplayPlanner.displayedRows(
            rows: app.switcherCoordinator.rows,
            selectedIndex: app.switcherCoordinator.selectedCollectionIndex,
            returnIndexFromEverywhere: app.switcherCoordinator.returnCollectionIndexBeforeEverywhere,
            selectedConfigurationID: app.settings.selectedConfigurationID
        ).compactMap { plan in
            let rowIndex = plan.rowIndex
            guard app.switcherCoordinator.rows.indices.contains(rowIndex) else {
                return nil
            }
            var row = app.switcherCoordinator.rows[rowIndex]
            if rowIndex == app.switcherCoordinator.selectedCollectionIndex,
               app.switcherCoordinator.searchController.isActive {
                row.items = app.switcherCoordinator.items
            }
            return (row, plan.role)
        }
    }

    func selectedConfigurationSwitcherRowIndex() -> Int {
        SwitcherRowDisplayPlanner.selectedConfigurationRowIndex(
            rows: app.switcherCoordinator.rows,
            selectedConfigurationID: app.settings.selectedConfigurationID
        )
    }

    func selectedSwitcherRow() -> SwitcherCollectionRow? {
        guard app.switcherCoordinator.rows.indices.contains(app.switcherCoordinator.selectedCollectionIndex) else {
            return nil
        }
        return app.switcherCoordinator.rows[app.switcherCoordinator.selectedCollectionIndex]
    }

    func isSelectedSwitcherRow(_ row: SwitcherCollectionRow) -> Bool {
        guard let selectedRow = selectedSwitcherRow() else {
            return false
        }
        return selectedRow.configuration.id == row.configuration.id
    }

    func validSwitcherReturnIndexFromEverywhere() -> Int? {
        SwitcherRowDisplayPlanner.validReturnIndexFromEverywhere(
            rows: app.switcherCoordinator.rows,
            returnIndex: app.switcherCoordinator.returnCollectionIndexBeforeEverywhere
        )
    }

    func switcherCollectionTitleText(for row: SwitcherCollectionRow) -> String {
        let title = SwitcherLayoutEngine.collectionTitleText(
            for: row,
            orderedDisplayIDs: app.displays.map(\.id),
            desktopNames: app.settings.desktopNames ?? [:]
        )
        guard isSelectedSwitcherRow(row),
              app.switcherCoordinator.searchController.isActive else {
            return leadsToSettings(row) ? title + Self.settingsArrow : title
        }
        return "\(title)  Search: \(app.switcherCoordinator.searchController.query)"
    }

    private static let settingsArrow = " ›"

    /// A click on the title of the apps without a place opens the page where the user sorts them.
    private func leadsToSettings(_ row: SwitcherCollectionRow) -> Bool {
        row.kind == .unsorted && isSelectedSwitcherRow(row) && !app.switcherCoordinator.searchController.isActive
    }

    func switcherCollectionTitle(for row: SwitcherCollectionRow, appearance: SwitcherRowAppearance) -> NSAttributedString {
        if !row.isCollection {
            let title = NSMutableAttributedString(
                string: row.configuration.name,
                attributes: [
                    .font: appearance.titleFont,
                    .foregroundColor: NSColor.labelColor
                ]
            )
            if leadsToSettings(row) {
                title.append(NSAttributedString(
                    string: Self.settingsArrow,
                    attributes: [
                        .font: appearance.titleFont,
                        .foregroundColor: NSColor.tertiaryLabelColor
                    ]
                ))
            }
            appendSwitcherSearchTitleIfNeeded(to: title, row: row, appearance: appearance)
            return title
        }

        let collectionNumber = row.configurationIndex + 1
        let primaryText = "\(row.configuration.name) – \(collectionNumber)"
        let desktopText = switcherDesktopText(for: row.configuration)
        let title = NSMutableAttributedString(
            string: primaryText,
            attributes: [
                .font: appearance.titleFont,
                .foregroundColor: NSColor.labelColor
            ]
        )

        if desktopText.isEmpty {
            appendSwitcherSearchTitleIfNeeded(to: title, row: row, appearance: appearance)
            return title
        }

        title.append(NSAttributedString(
            string: " – \(desktopText)",
            attributes: [
                .font: appearance.titleFont,
                .foregroundColor: NSColor.secondaryLabelColor
            ]
        ))
        appendSwitcherSearchTitleIfNeeded(to: title, row: row, appearance: appearance)
        return title
    }

    private func appendSwitcherSearchTitleIfNeeded(
        to title: NSMutableAttributedString,
        row: SwitcherCollectionRow,
        appearance: SwitcherRowAppearance
    ) {
        guard isSelectedSwitcherRow(row),
              app.switcherCoordinator.searchController.isActive else {
            return
        }

        title.append(NSAttributedString(
            string: "  Search: \(app.switcherCoordinator.searchController.query)",
            attributes: [
                .font: appearance.titleFont,
                .foregroundColor: NSColor.controlAccentColor
            ]
        ))
    }

    func switcherDesktopText(for configuration: DesktopConfiguration) -> String {
        SwitcherLayoutEngine.desktopText(
            for: configuration,
            orderedDisplayIDs: app.displays.map(\.id),
            desktopNames: app.settings.desktopNames ?? [:]
        )
    }

    private func renderSwitcherRow(
        into renderer: SwitcherRenderer,
        slot: Int,
        row: SwitcherCollectionRow,
        role: String,
        metrics: SwitcherLayoutMetrics,
        usageScales: [CGFloat],
        usageIconSizeRange: SwitcherIconSizeRange,
        rowIndexByConfigurationID: [UUID: Int]
    ) -> RenderedSwitcherRow? {
        DesktopCollectionsProfiler.measure(
            "Switcher.makeRow",
            thresholdMs: 6,
            metadata: "role=\(role) collectionIndex=\(row.configurationIndex) apps=\(row.items.count) collection=\"\(row.configuration.name)\""
        ) {
            guard let rowView = renderer.dequeueRowView(at: slot) else {
                return nil
            }

            let isCurrentRow = isSelectedSwitcherRow(row)
            let rowIndex = rowIndexByConfigurationID[row.configuration.id] ?? row.configurationIndex
            let appearance = isCurrentRow ? metrics.currentAppearance : metrics.neighborAppearance
            let titleText = switcherCollectionTitleText(for: row)
            let titleValue = switcherCollectionTitle(for: row, appearance: appearance)

            rowView.titleHeight = appearance.titleHeight
            rowView.titleSpacing = metrics.spacing.title
            rowView.iconRowWidth = metrics.iconRowWidth
            rowView.iconFlowHeight = appearance.grid.height(items: row.items.count, in: metrics.iconRowWidth)
            rowView.iconFlow.grid = appearance.grid

            renderer.configureTitleOverlay(
                at: slot,
                text: titleText,
                attributedTitle: titleValue,
                appearance: appearance,
                isCurrent: isCurrentRow,
                toolTip: leadsToSettings(row) ? "Open, but in no collection. Click to sort them." : nil,
                onClick: titleAction(for: row, at: rowIndex)
            )

            var renderedIcons: [RenderedSwitcherIcon] = []
            renderedIcons.reserveCapacity(row.items.count)
            for (index, item) in row.items.enumerated() {
                let usesWindowPerCollection = app.collectionWindowController.usesWindowPerCollectionBehavior(item)
                let quickAccessRunningScale: CGFloat = row.isEverywhereRow && item.isRunning ? 1.10 : 1
                let iconScale = min(
                    CGFloat(usageIconSizeRange.maximum),
                    max(CGFloat(usageIconSizeRange.minimum), usageScales[index] * quickAccessRunningScale)
                )
                let tile = rowView.iconFlow.dequeueTile(at: index)
                iconViewFactory.configureSwitcherIcon(
                    tile,
                    item: item,
                    index: index,
                    rowIndex: rowIndex,
                    rowConfigurationID: row.configuration.id,
                    status: app.switcherCoordinator.placementController.status(
                        for: item,
                        in: row,
                        opensWindowPerCollection: usesWindowPerCollection
                    ),
                    isQuickAccessRow: row.isEverywhereRow,
                    isCurrentRow: isCurrentRow,
                    iconScale: iconScale,
                    appearance: appearance
                )
                renderedIcons.append(RenderedSwitcherIcon(
                    key: item.dedupeKey,
                    view: tile,
                    usesWindowPerCollection: usesWindowPerCollection
                ))
            }
            let isSearching = isCurrentRow && app.switcherCoordinator.searchController.isActive
            rowView.iconFlow.finishTilePass(
                activeCount: row.items.count,
                emptyMessage: isSearching ? "No matching apps" : "No apps",
                messageFontSize: appearance.messageFontSize,
                alpha: isCurrentRow ? 1 : appearance.dimmed
            )

            return RenderedSwitcherRow(
                isCurrent: isCurrentRow,
                isQuickAccess: row.isEverywhereRow,
                rowIndex: rowIndex,
                icons: renderedIcons
            )
        }
    }

    private func titleAction(for row: SwitcherCollectionRow, at rowIndex: Int) -> (() -> Void)? {
        if !isSelectedSwitcherRow(row) {
            return { [weak self] in
                self?.app.switcherCoordinator.inputSelectionController.selectSwitcherCollection(at: rowIndex)
            }
        }
        return leadsToSettings(row) ? { [weak self] in
            self?.app.settingsWindowCoordinator.showUnsortedApps()
        } : nil
    }

    private func updateSwitcherConnectionLines(for rows: [RenderedSwitcherRow], in renderer: SwitcherRenderer) {
        guard let connectionView = renderer.connectionView else {
            return
        }
        guard app.switcherCoordinator.optionsController.shouldConnectQuickAccessDuplicates else {
            connectionView.connections = []
            return
        }

        let quickAccessIcons = rows
            .filter(\.isQuickAccess)
            .flatMap(\.icons)
            .filter(\.usesWindowPerCollection)
        let selectedCollectionIndex = validSwitcherReturnIndexFromEverywhere() ??
            app.switcherCoordinator.selectedCollectionIndex
        let collectionIconsByKey = Dictionary(grouping: rows
            .filter { !$0.isQuickAccess && $0.rowIndex == selectedCollectionIndex }
            .flatMap(\.icons), by: \.key)

        connectionView.connections = quickAccessIcons.flatMap { quickAccessIcon in
            (collectionIconsByKey[quickAccessIcon.key] ?? []).map { collectionIcon in
                SwitcherConnectionView.Connection(
                    source: quickAccessIcon.view,
                    destination: collectionIcon.view
                )
            }
        }
    }

    func showSwitcherPanel(reusingLastMetrics: Bool = true) {
        let renderer = app.switcherCoordinator.renderer
        guard let panel = renderer.panel, let screen = switcherScreen() else {
            return
        }

        let screenFrame = screen.frame
        let metrics = (reusingLastMetrics ? renderer.lastRenderedMetrics : nil) ??
            switcherLayoutMetrics(for: screen)
        renderer.overlayView?.panelSize = NSSize(width: metrics.panelWidth, height: metrics.panelHeight)
        if panel.frame != screenFrame {
            panel.setFrame(screenFrame, display: true)
        }
        renderer.overlayView?.layout()
        renderer.rowsCanvas?.layoutRowsAndTitles()
        guard !panel.isVisible || !panel.isKeyWindow || !NSApp.isActive else {
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(panel.contentView)
    }

    func switcherLayoutMetrics(for screen: NSScreen? = nil) -> SwitcherLayoutMetrics {
        switcherLayoutMetrics(for: screen, displayedRows: displayedSwitcherRows())
    }

    func switcherLayoutMetrics(
        for screen: NSScreen? = nil,
        displayedRows: [(row: SwitcherCollectionRow, role: String)]
    ) -> SwitcherLayoutMetrics {
        DesktopCollectionsProfiler.measure("Switcher.layoutMetrics", thresholdMs: 2) {
            layoutEngine(for: screen, displayedRows: displayedRows).metrics()
        }
    }

    private func layoutEngine(
        for screen: NSScreen? = nil,
        displayedRows: [(row: SwitcherCollectionRow, role: String)]
    ) -> SwitcherLayoutEngine {
        SwitcherLayoutEngine(
            visibleFrame: visibleFrameOverride ?? (screen ?? switcherScreen())?.visibleFrame ?? .zero,
            displayedRows: displayedRows.map { SwitcherLayoutRow(row: $0.row, role: $0.role) },
            selectedRowID: selectedSwitcherRow()?.configuration.id,
            orderedDisplayIDs: app.displays.map(\.id),
            desktopNames: app.settings.desktopNames ?? [:],
            titleOverridesByRowID: Dictionary(uniqueKeysWithValues: displayedRows.map {
                ($0.row.configuration.id, switcherCollectionTitleText(for: $0.row))
            }),
            fitsIconSizesToAvailableSpace: app.switcherCoordinator.optionsController
                .shouldFitIconSizesToAvailableSpace,
            fitToSpaceIconSizeRange: app.switcherCoordinator.optionsController
                .fitToSpaceIconSizeRange,
            usageIconSizeRange: app.switcherCoordinator.optionsController.isAdaptiveSizingEnabled ?
                app.switcherCoordinator.optionsController.usageIconSizeRange :
                .defaultUsage
        )
    }

    /// Nil only without any display, for example while a closed laptop loses its monitor.
    func switcherScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouseLocation) } ??
            NSScreen.main ??
            NSScreen.screens.first
    }
}
