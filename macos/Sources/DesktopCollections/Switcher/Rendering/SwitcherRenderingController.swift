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

    func renderSwitcherItems() {
        let renderer = app.switcherCoordinator.renderer
        guard renderer.rowsCanvas != nil else {
            return
        }

        renderer.beginRenderPass()
        let displayedRows = displayedSwitcherRows()
        let metrics = switcherLayoutMetrics(displayedRows: displayedRows)
        let selectedConfiguration = app.settings.configurations.first {
            $0.id == app.settings.selectedConfigurationID
        }
        var rowIndexByConfigurationID: [UUID: Int] = [:]
        var configurationByID: [UUID: DesktopConfiguration] = [:]
        rowIndexByConfigurationID.reserveCapacity(app.switcherCoordinator.rows.count)
        configurationByID.reserveCapacity(app.switcherCoordinator.rows.count)
        for (idx, row) in app.switcherCoordinator.rows.enumerated() {
            rowIndexByConfigurationID[row.configuration.id] = idx
            if !row.isEverywhereRow {
                configurationByID[row.configuration.id] = row.configuration
            }
        }

        let scalesByRow = app.switcherCoordinator.usageController.scalesByRow(
            displayedRows.map(\.row.items)
        )
        let usageIconSizeRange = app.switcherCoordinator.optionsController.usageIconSizeRange

        var renderedRows: [RenderedSwitcherRow] = []
        renderedRows.reserveCapacity(displayedRows.count)
        for (slot, displayedRow) in displayedRows.enumerated() {
            guard let renderedRow = renderSwitcherRow(
                slot: slot,
                row: displayedRow.row,
                role: displayedRow.role,
                metrics: metrics,
                usageScales: scalesByRow[slot],
                usageIconSizeRange: usageIconSizeRange,
                selectedConfiguration: selectedConfiguration,
                rowIndexByConfigurationID: rowIndexByConfigurationID,
                configurationByID: configurationByID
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
        updateSwitcherConnectionLines(for: renderedRows)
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
            return title
        }
        return "\(title)  Search: \(app.switcherCoordinator.searchController.query)"
    }

    func switcherCollectionTitle(for row: SwitcherCollectionRow, appearance: SwitcherRowAppearance) -> NSAttributedString {
        if row.isEverywhereRow {
            let title = NSMutableAttributedString(
                string: row.configuration.name,
                attributes: [
                    .font: appearance.titleFont,
                    .foregroundColor: NSColor.labelColor
                ]
            )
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
        slot: Int,
        row: SwitcherCollectionRow,
        role: String,
        metrics: SwitcherLayoutMetrics,
        usageScales: [CGFloat],
        usageIconSizeRange: SwitcherIconSizeRange,
        selectedConfiguration: DesktopConfiguration?,
        rowIndexByConfigurationID: [UUID: Int],
        configurationByID: [UUID: DesktopConfiguration]
    ) -> RenderedSwitcherRow? {
        DesktopCollectionsProfiler.measure(
            "Switcher.makeRow",
            thresholdMs: 6,
            metadata: "role=\(role) collectionIndex=\(row.configurationIndex) apps=\(row.items.count) collection=\"\(row.configuration.name)\""
        ) {
            let renderer = app.switcherCoordinator.renderer
            guard let rowView = renderer.dequeueRowView(at: slot) else {
                return nil
            }

            let isCurrentRow = isSelectedSwitcherRow(row)
            let rowIndex = rowIndexByConfigurationID[row.configuration.id] ?? row.configurationIndex
            let appearance = isCurrentRow ? metrics.currentAppearance : metrics.neighborAppearance
            let titleText = switcherCollectionTitleText(for: row)
            let titleValue = switcherCollectionTitle(for: row, appearance: appearance)
            let titleHeight = ceil(appearance.titleFont.ascender - appearance.titleFont.descender + 4)
            let iconFlowHeight = SwitcherLayoutEngine.iconFlowHeight(
                itemCount: max(row.items.count, 1),
                width: metrics.iconRowWidth,
                appearance: appearance
            )

            rowView.titleHeight = titleHeight
            rowView.iconRowWidth = metrics.iconRowWidth
            rowView.iconFlowHeight = iconFlowHeight
            rowView.iconFlow.itemSize = appearance.itemSize
            rowView.iconFlow.horizontalSpacing = appearance.horizontalSpacing
            rowView.iconFlow.verticalSpacing = appearance.verticalSpacing
            rowView.iconFlow.preferredWidth = metrics.iconRowWidth

            renderer.configureTitleOverlay(
                at: slot,
                text: titleText,
                attributedTitle: titleValue,
                fontSize: appearance.titleFont.pointSize,
                isCurrent: isCurrentRow,
                onClick: isCurrentRow ? nil : { [weak self] in
                    self?.app.switcherCoordinator.inputSelectionController.selectSwitcherCollection(at: rowIndex)
                }
            )

            var renderedIcons: [RenderedSwitcherIcon] = []
            renderedIcons.reserveCapacity(row.items.count)

            if row.items.isEmpty {
                let emptyText = isCurrentRow && app.switcherCoordinator.searchController.isActive ?
                    "No matching apps" :
                    "No apps"
                rowView.iconFlow.finishTilePass(
                    activeCount: 0,
                    emptyMessage: emptyText,
                    isCurrentRow: isCurrentRow
                )
            } else {
                for (index, item) in row.items.enumerated() {
                    let usesWindowPerCollection = app.collectionWindowController
                        .usesWindowPerCollectionBehavior(item)
                    let showsOpenWindowAccent = item.showsEverywhereOpenWindowAccent &&
                        (row.isEverywhereRow || item.collectionRole == .everywhereMirror)
                    let collectionWindowConfiguration = row.isEverywhereRow && usesWindowPerCollection ?
                        selectedConfiguration : nil
                    let searchTarget = item.searchTargetConfigurationID.flatMap { configurationByID[$0] }
                    let basePlacementStatus: SwitcherAppPlacementStatus
                    if showsOpenWindowAccent {
                        basePlacementStatus = SwitcherAppPlacementStatus(
                            isMisplaced: false,
                            note: "Running",
                            detail: "\(item.name) is in Quick Access and has an open shared window."
                        )
                    } else if let collectionWindowConfiguration {
                        basePlacementStatus = app.switcherCoordinator.placementController
                            .switcherPlacementStatusForRendering(
                                item: item,
                                configuration: collectionWindowConfiguration
                            )
                    } else if row.isEverywhereRow {
                        basePlacementStatus = SwitcherAppPlacementStatus(
                            isMisplaced: false,
                            note: "Quick Access",
                            detail: "\(item.name) is available from Quick Access."
                        )
                    } else {
                        basePlacementStatus = app.switcherCoordinator.placementController
                            .switcherPlacementStatusForRendering(
                                item: item,
                                configuration: searchTarget ?? row.configuration
                            )
                    }
                    let placementStatus = SwitcherUnexpectedPlacementFormatter.status(
                        for: item,
                        configuration: row.configuration,
                        baseStatus: basePlacementStatus,
                        targetConfigurationName: searchTarget?.name
                    )
                    let usageScale = usageScales[index]
                    let quickAccessRunningScale: CGFloat = row.isEverywhereRow && item.isRunning ? 1.10 : 1
                    let iconScale = min(
                        CGFloat(usageIconSizeRange.maximum),
                        max(
                            CGFloat(usageIconSizeRange.minimum),
                            usageScale * quickAccessRunningScale
                        )
                    )
                    let tile = rowView.iconFlow.dequeueTile(at: index)
                    iconViewFactory.configureSwitcherIcon(
                        tile,
                        item: item,
                        index: index,
                        rowIndex: rowIndex,
                        rowConfigurationID: row.configuration.id,
                        placementStatus: placementStatus,
                        showsGreenAccent: searchTarget == nil && (
                            item.collectionRole == .unexpectedlyPresent ||
                                (item.collectionRole == .searchOnly && SwitcherSearchOnlyWindowPlanner
                                    .showsLocalOpenWindowAccent(
                                        openWindowConfigurationIDs: item.openWindowConfigurationIDs,
                                        hasOpenNormalWindow: item.hasOpenNormalWindow,
                                        isAssignedToAllDesktops: item.isAssignedToAllDesktops,
                                        currentConfigurationID: row.configuration.id
                                    ))
                        ),
                        isQuickAccessRow: row.isEverywhereRow,
                        isCurrentRow: isCurrentRow,
                        showsOpenWindowAccent: showsOpenWindowAccent,
                        iconScale: iconScale,
                        appearance: appearance
                    )
                    renderedIcons.append(RenderedSwitcherIcon(
                        key: item.dedupeKey,
                        view: tile,
                        usesWindowPerCollection: usesWindowPerCollection
                    ))
                }
                rowView.iconFlow.finishTilePass(
                    activeCount: row.items.count,
                    emptyMessage: nil,
                    isCurrentRow: isCurrentRow
                )
            }

            return RenderedSwitcherRow(
                isCurrent: isCurrentRow,
                isQuickAccess: row.isEverywhereRow,
                rowIndex: rowIndex,
                icons: renderedIcons
            )
        }
    }

    private func updateSwitcherConnectionLines(for rows: [RenderedSwitcherRow]) {
        guard let connectionView = app.switcherCoordinator.renderer.connectionView else {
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
            ).metrics()
        }
    }

    /// Nil only without any display, for example while a closed laptop loses its monitor.
    func switcherScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouseLocation) } ??
            NSScreen.main ??
            NSScreen.screens.first
    }
}
