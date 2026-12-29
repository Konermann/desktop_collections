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

    /// Shows the rows with everything that is selected.
    ///
    /// - Parameter preview: The views in the settings. Without them, the switcher itself shows the rows.
    func renderSwitcherItems(into preview: SwitcherRenderer? = nil) {
        let switcher = app.switcherCoordinator, renderer = preview ?? switcher.renderer
        let neighbors = preview == nil ? switcher.inputSelectionController.rowsWithinOneKey : []
        guard let scene = renderer.scene(
            for: selectedSwitcherRow()?.configuration.id,
            keeping: Set(neighbors.map { switcher.rows[$0].configuration.id })
        ) else {
            return
        }
        // Whatever has changed here can also have changed there.
        renderer.forgetReadyScenes()
        renderer.show(scene)
        renderer.updatePointerAreas()
        draw(in: scene, smallIn: preview?.overlayView?.frame.size)
        renderer.fitOverlay()
        if preview == nil {
            switcher.preparation.drawNeighbors()
        }
    }

    /// - Parameter room: How much room the small switcher in the settings has.
    func draw(in scene: SwitcherScene, smallIn room: NSSize? = nil) {
        scene.beginRenderPass()
        app.switcherCoordinator.placementController.updateNames()
        let displayedRows = displayedSwitcherRows()
        let metrics = room.map(layoutEngine(displayedRows: displayedRows).smallMetrics) ??
            switcherLayoutMetrics(displayedRows: displayedRows)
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
            let renderedRow = renderSwitcherRow(
                into: scene,
                slot: slot,
                row: displayedRow.row,
                role: displayedRow.role,
                metrics: metrics,
                usageScales: scalesByRow[slot],
                usageIconSizeRange: usageIconSizeRange,
                rowIndexByConfigurationID: rowIndexByConfigurationID
            )
            renderedRows.append(renderedRow)
            scene.setTiles(renderedRow.icons.map(\.view), forRowAt: renderedRow.rowIndex)
        }

        scene.endRenderPass(
            metrics: metrics,
            highlighting: app.switcherCoordinator.selectedCollectionIndex,
            item: app.switcherCoordinator.selectedIndex
        )
        updateSwitcherConnectionLines(for: renderedRows, in: scene)
    }

    func updateSelectedSwitcherItemHighlight() {
        guard let scene = app.switcherCoordinator.renderer.scene, highlightSelectedItem(in: scene) else {
            renderSwitcherItems()
            return
        }
    }

    /// Returns whether the scene shows the selected row with all of its apps.
    func highlightSelectedItem(in scene: SwitcherScene) -> Bool {
        scene.highlight(
            row: app.switcherCoordinator.selectedCollectionIndex,
            item: app.switcherCoordinator.selectedIndex,
            of: app.switcherCoordinator.items.count
        )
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
        into scene: SwitcherScene,
        slot: Int,
        row: SwitcherCollectionRow,
        role: String,
        metrics: SwitcherLayoutMetrics,
        usageScales: [CGFloat],
        usageIconSizeRange: SwitcherIconSizeRange,
        rowIndexByConfigurationID: [UUID: Int]
    ) -> RenderedSwitcherRow {
        DesktopCollectionsProfiler.measure(
            "Switcher.makeRow",
            thresholdMs: 6,
            metadata: "role=\(role) collectionIndex=\(row.configurationIndex) apps=\(row.items.count) collection=\"\(row.configuration.name)\""
        ) {
            let rowView = scene.dequeueRowView(at: slot)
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

            scene.configureTitle(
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

    private func updateSwitcherConnectionLines(for rows: [RenderedSwitcherRow], in scene: SwitcherScene) {
        let connectionView = scene.connectionView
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

    func showSwitcherPanel() {
        guard let panel = app.switcherCoordinator.renderer.panel, let screen = switcherScreen() else {
            return
        }
        fitPanel(to: screen)
        guard !panel.isVisible || !panel.isKeyWindow || !NSApp.isActive else {
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(panel.contentView)
    }

    /// The panel covers the whole display, with the rows in the middle.
    func fitPanel(to screen: NSScreen) {
        let renderer = app.switcherCoordinator.renderer
        if let panel = renderer.panel, panel.frame != screen.frame {
            panel.setFrame(screen.frame, display: true)
        }
        renderer.overlayView?.layout()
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
            visibleFrame: screen.map { visibleFrameOverride ?? $0.visibleFrame } ?? visibleFrame,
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

    /// Where the rows have to fit in.
    var visibleFrame: NSRect {
        visibleFrameOverride ?? switcherScreen()?.visibleFrame ?? .zero
    }

    /// Nil only without any display, for example while a closed laptop loses its monitor.
    func switcherScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouseLocation) } ??
            NSScreen.main ??
            NSScreen.screens.first
    }
}
