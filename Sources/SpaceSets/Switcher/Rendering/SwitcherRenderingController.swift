import AppKit
import Foundation

final class SwitcherRenderingController {
    private struct RenderedSwitcherRow {
        var view: NSView
        var titlePlaceholder: NSTextField
        var titleText: String
        var title: NSAttributedString
        var isCurrent: Bool
    }

    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func buildSwitcherPanelIfNeeded() {
        app.switcherCoordinator.session.renderer.buildPanelIfNeeded(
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
        let profiler = SpaceSetsProfiler(
            "Switcher.renderItems",
            metadata: "rows=\(app.switcherCoordinator.rows.count) selectedCollectionIndex=\(app.switcherCoordinator.selectedCollectionIndex) selectedItemIndex=\(app.switcherCoordinator.selectedIndex)"
        )
        var profileResult = "result=unknown"
        defer {
            profiler.end(profileResult)
        }

        guard let switcherStack = app.switcherCoordinator.stack else {
            profileResult = "result=no_stack"
            return
        }

        profiler.measure("clear_title_overlay") {
            for subview in app.switcherCoordinator.titleOverlayView?.subviews ?? [] {
                subview.removeFromSuperview()
            }
        }

        profiler.measure("clear_rows", metadata: "oldRows=\(switcherStack.arrangedSubviews.count)") {
            for subview in switcherStack.arrangedSubviews {
                switcherStack.removeArrangedSubview(subview)
                subview.removeFromSuperview()
            }
        }

        var renderedRows: [RenderedSwitcherRow] = []
        let displayedRows = profiler.measure("displayed_rows") {
            displayedSwitcherRows()
        }
        let metrics = profiler.measure("layout_metrics") {
            switcherLayoutMetrics(displayedRows: displayedRows)
        }
        profiler.measure("make_rows", metadata: "displayedRows=\(displayedRows.count)") {
            for displayedRow in displayedRows {
                let renderedRow = makeSwitcherRow(
                    row: displayedRow.row,
                    role: displayedRow.role,
                    metrics: metrics
                )
                renderedRows.append(renderedRow)
                switcherStack.addArrangedSubview(renderedRow.view)
            }
        }

        profiler.measure("title_overlays", metadata: "renderedRows=\(renderedRows.count)") {
            for renderedRow in renderedRows {
                addSwitcherTitleOverlay(for: renderedRow)
            }
        }
        let renderedAppCount = displayedRows.reduce(0) { $0 + $1.row.items.count }
        profileResult = "result=ok displayedRows=\(displayedRows.count) renderedApps=\(renderedAppCount)"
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
            orderedDisplayIDs: app.displays.map(\.id)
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
            orderedDisplayIDs: app.displays.map(\.id)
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
        SpaceSetsProfiler.measure(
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
            iconFlow.alphaValue = isCurrentRow ? 1 : 0.36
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
                emptyLabel.frame = NSRect(x: 0, y: 0, width: 180, height: 24)
                iconFlow.addSubview(emptyLabel)
            } else {
                for (index, item) in row.items.enumerated() {
                    let basePlacementStatus = row.isEverywhereRow ?
                        SwitcherAppPlacementStatus(
                            isMisplaced: false,
                            note: "Everywhere",
                            detail: "\(item.name) is assigned to every collection."
                        ) :
                        app.switcherCoordinator.placementController.switcherPlacementStatusForRendering(
                            item: item,
                            configuration: row.configuration
                        )
                    let placementStatus = item.collectionRole == .unexpectedlyPresent ?
                        SwitcherAppPlacementStatus(
                            isMisplaced: false,
                            note: "Unassigned\n\(basePlacementStatus.note)",
                            detail: "\(item.name) has a window on \(row.configuration.name), but is not assigned to this collection. \(basePlacementStatus.detail)"
                        ) :
                        basePlacementStatus
                    iconFlow.addSubview(makeSwitcherIcon(
                        item: item,
                        index: index,
                        rowIndex: rowIndex,
                        placementStatus: placementStatus,
                        isUnexpectedlyPresent: item.collectionRole == .unexpectedlyPresent,
                        appearance: appearance
                    ))
                }
            }

            return RenderedSwitcherRow(
                view: rowStack,
                titlePlaceholder: title,
                titleText: titleText,
                title: titleValue,
                isCurrent: isCurrentRow
            )
        }
    }

    private func addSwitcherTitleOverlay(for renderedRow: RenderedSwitcherRow) {
        guard let switcherTitleOverlayView = app.switcherCoordinator.titleOverlayView else {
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

    private func makeSwitcherIcon(
        item: SwitcherItem,
        index: Int,
        rowIndex: Int,
        placementStatus: SwitcherAppPlacementStatus,
        isUnexpectedlyPresent: Bool,
        appearance: SwitcherRowAppearance
    ) -> NSView {
        let tile = SwitcherIconView()
        tile.isSelected = rowIndex == app.switcherCoordinator.selectedCollectionIndex && index == app.switcherCoordinator.selectedIndex
        tile.isMisplaced = placementStatus.isMisplaced
        tile.isUnexpectedlyPresent = isUnexpectedlyPresent
        tile.onClick = { [weak self] in
            guard let self,
                  self.app.switcherCoordinator.rows.indices.contains(rowIndex) else {
                return
            }
            if self.app.switcherCoordinator.selectedCollectionIndex != rowIndex {
                self.app.switcherCoordinator.inputSelectionController.rememberSelectedSwitcherIndexForCurrentCollection()
                self.app.switcherCoordinator.selectedCollectionIndex = rowIndex
                self.app.switcherCoordinator.selectedIndex = index
                self.app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
            } else {
                self.app.switcherCoordinator.inputSelectionController.selectSwitcherItem(index: index)
            }
            self.app.switcherCoordinator.activationController.activateSwitcherItem(at: index)
        }
        tile.onHover = { [weak self] in
            guard self?.app.switcherCoordinator.selectedCollectionIndex == rowIndex,
                  self?.app.switcherCoordinator.inputSelectionController.shouldHonorSwitcherHover == true else {
                return
            }
            self?.app.switcherCoordinator.inputSelectionController.selectSwitcherItem(index: index)
        }
        tile.onMouseMoved = { [weak self] event in
            self?.app.switcherCoordinator.inputSelectionController.recordSwitcherMouseMovement(event)
            guard self?.app.switcherCoordinator.selectedCollectionIndex == rowIndex else {
                return
            }
            self?.app.switcherCoordinator.inputSelectionController.selectSwitcherItem(index: index)
        }
        tile.translatesAutoresizingMaskIntoConstraints = true
        tile.toolTip = placementStatus.detail

        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .centerX
        content.spacing = appearance.contentSpacing
        content.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(content)

        let imageView = NSImageView()
        imageView.image = app.switcherCoordinator.appIdentityLookupController.switcherIcon(for: item)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.widthAnchor.constraint(equalToConstant: appearance.imageSize).isActive = true
        imageView.heightAnchor.constraint(equalToConstant: appearance.imageSize).isActive = true

        content.addArrangedSubview(imageView)

        let placementLabel = NSTextField(labelWithString: placementStatus.note)
        placementLabel.font = .systemFont(
            ofSize: appearance.placementFontSize,
            weight: placementStatus.isMisplaced ? .semibold : .medium
        )
        if placementStatus.isMisplaced {
            placementLabel.textColor = .systemRed
        } else if isUnexpectedlyPresent {
            placementLabel.textColor = .systemGreen
        } else {
            placementLabel.textColor = .secondaryLabelColor
        }
        placementLabel.alignment = .center
        placementLabel.lineBreakMode = .byTruncatingTail
        placementLabel.maximumNumberOfLines = placementStatus.isMisplaced || isUnexpectedlyPresent ? 2 : 1
        placementLabel.widthAnchor.constraint(lessThanOrEqualToConstant: appearance.placementLabelWidth).isActive = true
        placementLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        content.addArrangedSubview(placementLabel)

        NSLayoutConstraint.activate([
            content.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            content.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
        ])

        return tile
    }

    func showSwitcherPanel() {
        let profiler = SpaceSetsProfiler("Switcher.showPanel")
        var profileResult = "result=unknown"
        defer {
            profiler.end(profileResult)
        }

        guard let panel = app.switcherCoordinator.panel else {
            profileResult = "result=no_panel"
            return
        }

        let screen = profiler.measure("screen") {
            switcherScreen()
        }
        let screenFrame = screen.frame
        let metrics = profiler.measure("layout_metrics") {
            switcherLayoutMetrics(for: screen)
        }
        profiler.measure("apply_frame", metadata: "panelWidth=\(Int(metrics.panelWidth)) panelHeight=\(Int(metrics.panelHeight))") {
            app.switcherCoordinator.containerWidthConstraint?.constant = metrics.panelWidth
            app.switcherCoordinator.containerHeightConstraint?.constant = metrics.panelHeight
            panel.setFrame(screenFrame, display: true)
        }
        profiler.measure("layout_subtree") {
            panel.contentView?.layoutSubtreeIfNeeded()
        }
        profiler.measure("activate_app") {
            NSApp.activate(ignoringOtherApps: true)
        }
        profiler.measure("order_panel") {
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(panel.contentView)
        }
        profileResult = "result=ok screenWidth=\(Int(screenFrame.width)) screenHeight=\(Int(screenFrame.height))"
    }

    func switcherLayoutMetrics(for screen: NSScreen? = nil) -> SwitcherLayoutMetrics {
        switcherLayoutMetrics(for: screen, displayedRows: displayedSwitcherRows())
    }

    func switcherLayoutMetrics(
        for screen: NSScreen? = nil,
        displayedRows: [(row: SwitcherCollectionRow, role: String)]
    ) -> SwitcherLayoutMetrics {
        SpaceSetsProfiler.measure("Switcher.layoutMetrics", thresholdMs: 2) {
            SwitcherLayoutEngine(
                visibleFrame: (screen ?? switcherScreen()).visibleFrame,
                displayedRows: displayedRows.map { SwitcherLayoutRow(row: $0.row, role: $0.role) },
                selectedRowID: selectedSwitcherRow()?.configuration.id,
                orderedDisplayIDs: app.displays.map(\.id),
                titleOverridesByRowID: Dictionary(uniqueKeysWithValues: displayedRows.map {
                    ($0.row.configuration.id, switcherCollectionTitleText(for: $0.row))
                })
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
