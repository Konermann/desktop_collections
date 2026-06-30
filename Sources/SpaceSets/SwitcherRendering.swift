import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
struct RenderedSwitcherRow {
    var view: NSView
    var titlePlaceholder: NSTextField
    var titleText: String
    var title: NSAttributedString
    var isCurrent: Bool
}

func buildSwitcherPanelIfNeeded() {
    switcherSession.renderer.buildPanelIfNeeded(
        onScroll: { [weak self] event in
            self?.handleSwitcherScroll(event)
        },
        onCancel: { [weak self] in
            self?.hideWindowSwitcher(restoreFocus: true)
        },
        onMouseMoved: { [weak self] event in
            self?.recordSwitcherMouseMovement(event)
        }
    )
}

func renderSwitcherItems() {
    let profiler = SpaceSetsProfiler(
        "Switcher.renderItems",
        metadata: "rows=\(switcherRows.count) selectedCollectionIndex=\(selectedSwitcherCollectionIndex) selectedItemIndex=\(selectedSwitcherIndex)"
    )
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    guard let switcherStack else {
        profileResult = "result=no_stack"
        return
    }

    profiler.measure("clear_title_overlay") {
        for subview in switcherTitleOverlayView?.subviews ?? [] {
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
    guard !switcherRows.isEmpty else {
        return []
    }

    let currentIndex = max(0, min(selectedSwitcherCollectionIndex, switcherRows.count - 1))
    let selectedRow = switcherRows[currentIndex]
    let everywhereIndex = switcherRows.firstIndex { $0.isEverywhereRow }
    let normalIndices = switcherRows.indices.filter { !switcherRows[$0].isEverywhereRow }
    var rows: [(Int, String)] = []

    if let everywhereIndex {
        rows.append((everywhereIndex, selectedRow.isEverywhereRow ? "current" : "everywhere"))
    }

    if selectedRow.isEverywhereRow {
        let fallbackIndex = validSwitcherReturnIndexFromEverywhere() ?? selectedConfigurationSwitcherRowIndex()
        if switcherRows.indices.contains(fallbackIndex),
           !switcherRows[fallbackIndex].isEverywhereRow {
            rows.append((fallbackIndex, "next"))
        }
    } else if let currentNormalPosition = normalIndices.firstIndex(of: currentIndex) {
        let normalCount = normalIndices.count
        if normalCount > 1 {
            rows.append((normalIndices[(currentNormalPosition - 1 + normalCount) % normalCount], "previous"))
        }
        rows.append((currentIndex, "current"))
        if normalCount > 1 {
            rows.append((normalIndices[(currentNormalPosition + 1) % normalCount], "next"))
        }
    } else {
        rows.append((currentIndex, "current"))
    }

    var seen = Set<UUID>()
    return rows.compactMap { rowIndex, role in
        guard switcherRows.indices.contains(rowIndex) else {
            return nil
        }
        let row = switcherRows[rowIndex]
        guard !seen.contains(row.configuration.id) else {
            return nil
        }
        seen.insert(row.configuration.id)
        return (row, role)
    }
}

func selectedConfigurationSwitcherRowIndex() -> Int {
    if let selectedID = settings.selectedConfigurationID,
       let rowIndex = switcherRows.firstIndex(where: { !$0.isEverywhereRow && $0.configuration.id == selectedID }) {
        return rowIndex
    }
    return switcherRows.firstIndex { !$0.isEverywhereRow } ?? 0
}

func selectedSwitcherRow() -> SwitcherCollectionRow? {
    guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
        return nil
    }
    return switcherRows[selectedSwitcherCollectionIndex]
}

func isSelectedSwitcherRow(_ row: SwitcherCollectionRow) -> Bool {
    guard let selectedRow = selectedSwitcherRow() else {
        return false
    }
    return selectedRow.configuration.id == row.configuration.id
}

func validSwitcherReturnIndexFromEverywhere() -> Int? {
    guard let rowIndex = returnSwitcherCollectionIndexBeforeEverywhere,
          switcherRows.indices.contains(rowIndex),
          !switcherRows[rowIndex].isEverywhereRow else {
        return nil
    }
    return rowIndex
}

func switcherRowAppearance(isCurrent: Bool, scale: CGFloat = 1) -> SwitcherRowAppearance {
    SwitcherLayoutEngine.rowAppearance(isCurrent: isCurrent, scale: scale)
}

func switcherCollectionTitleText(for row: SwitcherCollectionRow) -> String {
    SwitcherLayoutEngine.collectionTitleText(
        for: row,
        orderedDisplayIDs: displays.map(\.id)
    )
}

func switcherCollectionTitle(for row: SwitcherCollectionRow, appearance: SwitcherRowAppearance) -> NSAttributedString {
    if row.isEverywhereRow {
        return NSAttributedString(
            string: row.configuration.name,
            attributes: [
                .font: appearance.titleFont,
                .foregroundColor: NSColor.labelColor
            ]
        )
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

    guard !desktopText.isEmpty else {
        return title
    }

    title.append(NSAttributedString(
        string: " – \(desktopText)",
        attributes: [
            .font: appearance.titleFont,
            .foregroundColor: NSColor.secondaryLabelColor
        ]
    ))
    return title
}

func switcherDesktopText(for configuration: DesktopConfiguration) -> String {
    SwitcherLayoutEngine.desktopText(
        for: configuration,
        orderedDisplayIDs: displays.map(\.id)
    )
}

func switcherIconColumnCount(for width: CGFloat, appearance: SwitcherRowAppearance) -> Int {
    SwitcherLayoutEngine.iconColumnCount(for: width, appearance: appearance)
}

func switcherIconWidth(columns: Int, appearance: SwitcherRowAppearance) -> CGFloat {
    SwitcherLayoutEngine.iconWidth(columns: columns, appearance: appearance)
}

func switcherIconRowWidth(itemCount: Int, maxContentWidth: CGFloat, appearance: SwitcherRowAppearance) -> CGFloat {
    SwitcherLayoutEngine.iconRowWidth(
        itemCount: itemCount,
        maxContentWidth: maxContentWidth,
        appearance: appearance
    )
}

func switcherIconFlowHeight(itemCount: Int, width: CGFloat, appearance: SwitcherRowAppearance) -> CGFloat {
    SwitcherLayoutEngine.iconFlowHeight(
        itemCount: itemCount,
        width: width,
        appearance: appearance
    )
}

func switcherTitleWidth(for row: SwitcherCollectionRow, appearance: SwitcherRowAppearance) -> CGFloat {
    ceil(switcherCollectionTitle(for: row, appearance: appearance).size().width)
}

func switcherRowHeight(row: SwitcherCollectionRow, width: CGFloat, appearance: SwitcherRowAppearance) -> CGFloat {
    SwitcherLayoutEngine.rowHeight(
        itemCount: row.items.count,
        width: width,
        appearance: appearance
    )
}

func makeSwitcherRow(row: SwitcherCollectionRow, role: String, metrics: SwitcherLayoutMetrics) -> RenderedSwitcherRow {
    return SpaceSetsProfiler.measure(
        "Switcher.makeRow",
        thresholdMs: 6,
        metadata: "role=\(role) collectionIndex=\(row.configurationIndex) apps=\(row.items.count) collection=\"\(row.configuration.name)\""
    ) {
    let isCurrentRow = isSelectedSwitcherRow(row)
    let rowIndex = switcherRows.firstIndex { $0.configuration.id == row.configuration.id } ?? row.configurationIndex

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
        let emptyLabel = NSTextField(labelWithString: "No apps")
        emptyLabel.font = .systemFont(ofSize: 11)
        emptyLabel.textColor = .tertiaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.frame = NSRect(x: 0, y: 0, width: 180, height: 24)
        iconFlow.addSubview(emptyLabel)
    } else {
        for (index, item) in row.items.enumerated() {
            let placementStatus = row.isEverywhereRow ?
                SwitcherAppPlacementStatus(
                    isMisplaced: false,
                    note: "Everywhere",
                    detail: "\(item.name) is assigned to every collection."
                ) :
                switcherPlacementStatusForRendering(
                    item: item,
                    configuration: row.configuration
                )
            iconFlow.addSubview(makeSwitcherIcon(
                item: item,
                index: index,
                rowIndex: rowIndex,
                placementStatus: placementStatus,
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

func addSwitcherTitleOverlay(for renderedRow: RenderedSwitcherRow) {
    guard let switcherTitleOverlayView else {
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

func makeSwitcherIcon(
    item: SwitcherItem,
    index: Int,
    rowIndex: Int,
    placementStatus: SwitcherAppPlacementStatus,
    appearance: SwitcherRowAppearance
) -> NSView {
    let tile = SwitcherIconView()
    tile.isSelected = rowIndex == selectedSwitcherCollectionIndex && index == selectedSwitcherIndex
    tile.isMisplaced = placementStatus.isMisplaced
    tile.onClick = { [weak self] in
        guard let self,
              self.switcherRows.indices.contains(rowIndex) else {
            return
        }
        if self.selectedSwitcherCollectionIndex != rowIndex {
            self.rememberSelectedSwitcherIndexForCurrentCollection()
            self.selectedSwitcherCollectionIndex = rowIndex
            self.selectedSwitcherIndex = index
            self.refreshSelectedSwitcherItems()
        } else {
            self.selectSwitcherItem(index: index)
        }
        self.activateSwitcherItem(at: index)
    }
    tile.onHover = { [weak self] in
        guard self?.selectedSwitcherCollectionIndex == rowIndex,
              self?.shouldHonorSwitcherHover == true else {
            return
        }
        self?.selectSwitcherItem(index: index)
    }
    tile.onMouseMoved = { [weak self] event in
        self?.recordSwitcherMouseMovement(event)
        guard self?.selectedSwitcherCollectionIndex == rowIndex else {
            return
        }
        self?.selectSwitcherItem(index: index)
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
    imageView.image = switcherIcon(for: item)
    imageView.imageScaling = .scaleProportionallyUpOrDown
    imageView.widthAnchor.constraint(equalToConstant: appearance.imageSize).isActive = true
    imageView.heightAnchor.constraint(equalToConstant: appearance.imageSize).isActive = true

    content.addArrangedSubview(imageView)

    let placementLabel = NSTextField(labelWithString: placementStatus.note)
    placementLabel.font = .systemFont(ofSize: appearance.placementFontSize, weight: placementStatus.isMisplaced ? .semibold : .medium)
    placementLabel.textColor = placementStatus.isMisplaced ? .systemRed : .secondaryLabelColor
    placementLabel.alignment = .center
    placementLabel.lineBreakMode = .byTruncatingTail
    placementLabel.maximumNumberOfLines = placementStatus.isMisplaced ? 2 : 1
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

    guard let panel = switcherPanel else {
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
        switcherContainerWidthConstraint?.constant = metrics.panelWidth
        switcherContainerHeightConstraint?.constant = metrics.panelHeight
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
    return SpaceSetsProfiler.measure("Switcher.layoutMetrics", thresholdMs: 2) {
    SwitcherLayoutEngine(
        visibleFrame: (screen ?? switcherScreen()).visibleFrame,
        displayedRows: displayedRows.map { SwitcherLayoutRow(row: $0.row, role: $0.role) },
        selectedRowID: selectedSwitcherRow()?.configuration.id,
        orderedDisplayIDs: displays.map(\.id)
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
