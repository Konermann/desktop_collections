import AppKit
import Foundation

final class SwitcherRenderingController {
    private struct RenderedSwitcherIcon {
        var key: String
        var view: NSView
        var usesWindowPerCollection: Bool
    }

    private struct RenderedSwitcherRow {
        var view: NSView
        var titlePlaceholder: NSTextField
        var titleText: String
        var title: NSAttributedString
        var isCurrent: Bool
        var isQuickAccess: Bool
        var rowIndex: Int
        var icons: [RenderedSwitcherIcon]
    }

    private unowned let app: AppCoordinator
    private lazy var iconViewFactory = SwitcherIconViewFactory(app: app)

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
        guard let switcherStack = app.switcherCoordinator.renderer.stack else {
            return
        }

        for subview in app.switcherCoordinator.renderer.titleOverlayView?.subviews ?? [] {
            subview.removeFromSuperview()
        }

        for subview in switcherStack.arrangedSubviews {
            switcherStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        var renderedRows: [RenderedSwitcherRow] = []
        let displayedRows = displayedSwitcherRows()
        let metrics = switcherLayoutMetrics(displayedRows: displayedRows)
        for displayedRow in displayedRows {
            let renderedRow = makeSwitcherRow(
                row: displayedRow.row,
                role: displayedRow.role,
                metrics: metrics
            )
            renderedRows.append(renderedRow)
            switcherStack.addArrangedSubview(renderedRow.view)
        }

        for renderedRow in renderedRows {
            addSwitcherTitleOverlay(for: renderedRow)
        }
        updateSwitcherConnectionLines(for: renderedRows)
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

    private func switcherIconFlowHeight(itemCount: Int, width: CGFloat, appearance: SwitcherRowAppearance) -> CGFloat {
        SwitcherLayoutEngine.iconFlowHeight(
            itemCount: itemCount,
            width: width,
            appearance: appearance
        )
    }

    private func makeSwitcherRow(row: SwitcherCollectionRow, role: String, metrics: SwitcherLayoutMetrics) -> RenderedSwitcherRow {
        DesktopCollectionsProfiler.measure(
            "Switcher.makeRow",
            thresholdMs: 6,
            metadata: "role=\(role) collectionIndex=\(row.configurationIndex) apps=\(row.items.count) collection=\"\(row.configuration.name)\""
        ) {
            let isCurrentRow = isSelectedSwitcherRow(row)
            let rowIndex = app.switcherCoordinator.rows.firstIndex { $0.configuration.id == row.configuration.id } ?? row.configurationIndex

            let rowStack = NSStackView()
            rowStack.orientation = .vertical
            rowStack.alignment = .centerX
            rowStack.spacing = 5

            let appearance = isCurrentRow ? metrics.currentAppearance : metrics.neighborAppearance
            var renderedIcons: [RenderedSwitcherIcon] = []
            let titleText = switcherCollectionTitleText(for: row)
            let titleValue = switcherCollectionTitle(for: row, appearance: appearance)
            let title = SwitcherLabelField(labelWithString: titleText)
            title.font = appearance.titleFont
            title.textColor = .clear
            title.alignment = .center
            title.setContentHuggingPriority(.required, for: .horizontal)
            title.setContentCompressionResistancePriority(.required, for: .horizontal)
            rowStack.addArrangedSubview(title)

            let iconFlow = SwitcherIconFlowView()
            iconFlow.itemSize = appearance.itemSize
            iconFlow.horizontalSpacing = appearance.horizontalSpacing
            iconFlow.verticalSpacing = appearance.verticalSpacing
            iconFlow.preferredWidth = metrics.iconRowWidth
            iconFlow.translatesAutoresizingMaskIntoConstraints = false
            iconFlow.widthAnchor.constraint(equalToConstant: metrics.iconRowWidth).isActive = true
            let iconFlowHeight = switcherIconFlowHeight(
                itemCount: max(row.items.count, 1),
                width: metrics.iconRowWidth,
                appearance: appearance
            )
            iconFlow.heightAnchor.constraint(equalToConstant: iconFlowHeight).isActive = true
            rowStack.addArrangedSubview(iconFlow)

            if row.items.isEmpty {
                let emptyText = isCurrentRow && app.switcherCoordinator.searchController.isActive ?
                    "No matching apps" :
                    "No apps"
                let emptyLabel = NSTextField(labelWithString: emptyText)
                emptyLabel.font = .systemFont(ofSize: 11)
                emptyLabel.textColor = .tertiaryLabelColor
                emptyLabel.alignment = .center
                emptyLabel.alphaValue = isCurrentRow ? 1 : 0.36
                emptyLabel.frame = NSRect(x: 0, y: 0, width: 180, height: 24)
                iconFlow.addSubview(emptyLabel)
            } else {
                let usageIconSizeRange = app.switcherCoordinator.optionsController.usageIconSizeRange
                let usageScales = app.switcherCoordinator.usageController.scales(for: row.items)
                for (index, item) in row.items.enumerated() {
                    let showsOpenWindowAccent = item.showsEverywhereOpenWindowAccent &&
                        (row.isEverywhereRow || item.collectionRole == .everywhereMirror)
                    let selectedConfiguration = app.settings.configurations.first {
                        $0.id == app.settings.selectedConfigurationID
                    }
                    let collectionWindowConfiguration = row.isEverywhereRow &&
                        app.collectionWindowController.usesWindowPerCollectionBehavior(item) ?
                        selectedConfiguration : nil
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
                                configuration: row.configuration
                            )
                    }
                    let placementStatus = SwitcherUnexpectedPlacementFormatter.status(
                        for: item,
                        configuration: row.configuration,
                        baseStatus: basePlacementStatus,
                        targetConfigurationName: item.searchTargetConfigurationID.flatMap { targetID in
                            app.switcherCoordinator.rows.first(where: {
                                !$0.isEverywhereRow && $0.configuration.id == targetID
                            })?.configuration.name
                        }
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
                    let iconView = iconViewFactory.makeSwitcherIcon(
                        item: item,
                        index: index,
                        rowIndex: rowIndex,
                        rowConfigurationID: row.configuration.id,
                        placementStatus: placementStatus,
                        showsGreenAccent: item.collectionRole == .unexpectedlyPresent ||
                            (item.collectionRole == .searchOnly && SwitcherSearchOnlyWindowPlanner
                                .showsLocalOpenWindowAccent(
                                    openWindowConfigurationIDs: item.openWindowConfigurationIDs,
                                    hasOpenNormalWindow: item.hasOpenNormalWindow,
                                    isAssignedToAllDesktops: item.isAssignedToAllDesktops,
                                    currentConfigurationID: row.configuration.id
                                )),
                        isQuickAccessRow: row.isEverywhereRow,
                        isCurrentRow: isCurrentRow,
                        showsOpenWindowAccent: showsOpenWindowAccent,
                        iconScale: iconScale,
                        appearance: appearance
                    )
                    iconFlow.addSubview(iconView)
                    renderedIcons.append(RenderedSwitcherIcon(
                        key: item.dedupeKey,
                        view: iconView,
                        usesWindowPerCollection: app.collectionWindowController
                            .usesWindowPerCollectionBehavior(item)
                    ))
                }
            }

            return RenderedSwitcherRow(
                view: rowStack,
                titlePlaceholder: title,
                titleText: titleText,
                title: titleValue,
                isCurrent: isCurrentRow,
                isQuickAccess: row.isEverywhereRow,
                rowIndex: rowIndex,
                icons: renderedIcons
            )
        }
    }

    private func updateSwitcherConnectionLines(for rows: [RenderedSwitcherRow]) {
        guard let overlay = app.switcherCoordinator.renderer.titleOverlayView else {
            return
        }
        guard app.switcherCoordinator.optionsController.shouldConnectQuickAccessDuplicates else {
            overlay.connections = []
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

        overlay.connections = quickAccessIcons.flatMap { quickAccessIcon in
            (collectionIconsByKey[quickAccessIcon.key] ?? []).map { collectionIcon in
                SwitcherPassThroughOverlayView.Connection(
                    source: quickAccessIcon.view,
                    destination: collectionIcon.view
                )
            }
        }
    }

    private func addSwitcherTitleOverlay(for renderedRow: RenderedSwitcherRow) {
        guard let switcherTitleOverlayView = app.switcherCoordinator.renderer.titleOverlayView else {
            return
        }

        let title = SwitcherLabelField(labelWithString: renderedRow.titleText)
        title.translatesAutoresizingMaskIntoConstraints = false
        title.attributedStringValue = renderedRow.title
        title.alignment = .center
        title.alphaValue = renderedRow.isCurrent ? 1 : 0.36
        title.wantsLayer = true
        title.layer?.zPosition = 10_001
        title.setContentHuggingPriority(.required, for: .horizontal)
        title.setContentCompressionResistancePriority(.required, for: .horizontal)
        switcherTitleOverlayView.addSubview(title)

        NSLayoutConstraint.activate([
            title.centerXAnchor.constraint(equalTo: renderedRow.titlePlaceholder.centerXAnchor),
            title.centerYAnchor.constraint(equalTo: renderedRow.titlePlaceholder.centerYAnchor),
            title.widthAnchor.constraint(lessThanOrEqualTo: switcherTitleOverlayView.widthAnchor, constant: -28)
        ])
    }

    func showSwitcherPanel() {
        guard let panel = app.switcherCoordinator.renderer.panel else {
            return
        }

        let screen = switcherScreen()
        let screenFrame = screen.frame
        let metrics = switcherLayoutMetrics(for: screen)
        app.switcherCoordinator.renderer.containerWidthConstraint?.constant = metrics.panelWidth
        app.switcherCoordinator.renderer.containerHeightConstraint?.constant = metrics.panelHeight
        panel.setFrame(screenFrame, display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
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
                visibleFrame: (screen ?? switcherScreen()).visibleFrame,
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

    func switcherScreen() -> NSScreen {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouseLocation) } ??
            NSScreen.main ??
            NSScreen.screens[0]
    }
}
