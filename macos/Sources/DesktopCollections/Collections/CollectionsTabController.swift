import AppKit
import Foundation

final class CollectionsTabController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func makeCollectionsTab() -> NSView {
        let stack = makeTabStack()
        stack.addArrangedSubview(sectionTitle("Desktop Collections"))

        let contentRow = NSStackView()
        contentRow.orientation = .horizontal
        contentRow.alignment = .top
        contentRow.spacing = 18
        stack.addArrangedSubview(contentRow)

        let collectionStack = NSStackView()
        collectionStack.orientation = .vertical
        collectionStack.alignment = .leading
        collectionStack.spacing = 8

        let controls = horizontalRow()
        let addButton = toolbarButton(
            symbol: "plus",
            toolTip: "Add a desktop collection using the next default desktop mapping.",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.addConfiguration(_:))
        )
        let removeButton = toolbarButton(
            symbol: "minus",
            toolTip: "Delete the selected desktop collection.",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.removeConfiguration(_:))
        )
        let renameButton = toolbarButton(
            symbol: "pencil",
            toolTip: "Rename the selected collection. You can also double-click its name.",
            target: app.collectionsController,
            action: #selector(CollectionsController.renameSelectedCollection(_:))
        )
        let separator = NSBox()
        separator.boxType = .separator
        separator.widthAnchor.constraint(equalToConstant: 1).isActive = true
        separator.heightAnchor.constraint(equalToConstant: 22).isActive = true

        let refreshButton = toolbarButton(
            symbol: "arrow.clockwise",
            toolTip: "Rescan connected displays and add missing display assignments.",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.refreshDisplays(_:))
        )
        let resetButton = toolbarButton(
            symbol: "arrow.triangle.2.circlepath",
            toolTip: "Reset all desktop assignments from the current collection count and macOS native Desktop order.",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.resetCollectionDesktopNumbers(_:))
        )
        let equalizeButton = toolbarButton(
            symbol: "rectangle.3.group",
            toolTip: "Use Mission Control Accessibility to create or remove normal Spaces until every connected display has exactly one Space per collection, then reset desktop assignments. " +
                "Fullscreen Spaces are ignored; removing a Space may relocate its windows.",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.equalizeCollectionSpaces(_:))
        )

        controls.addArrangedSubview(addButton)
        controls.addArrangedSubview(removeButton)
        controls.addArrangedSubview(renameButton)
        controls.addArrangedSubview(separator)
        controls.addArrangedSubview(refreshButton)
        controls.addArrangedSubview(resetButton)
        controls.addArrangedSubview(equalizeButton)
        collectionStack.addArrangedSubview(controls)

        collectionStack.addArrangedSubview(makeCollectionTable())
        contentRow.addArrangedSubview(collectionStack)

        let detailStack = intrinsicHeightVerticalStack(spacing: 12)
        app.settingsUI.collections.assignmentTitleLabel = sectionTitle("Desktop Assignment")
        app.settingsUI.collections.assignmentTitleLabel.lineBreakMode = .byTruncatingTail
        app.settingsUI.collections.assignmentTitleLabel.widthAnchor.constraint(equalToConstant: 400).isActive = true
        detailStack.addArrangedSubview(app.settingsUI.collections.assignmentTitleLabel)

        app.settingsUI.collections.monitorStack = intrinsicHeightVerticalStack(spacing: 12)
        app.settingsUI.collections.monitorStackHeightConstraint =
            app.settingsUI.collections.monitorStack.heightAnchor.constraint(equalToConstant: 0)
        app.settingsUI.collections.monitorStackHeightConstraint.isActive = true
        detailStack.addArrangedSubview(app.settingsUI.collections.monitorStack)

        let actions = horizontalRow()
        let previousButton = toolbarButton(
            symbol: "chevron.left",
            toolTip: "Apply the previous desktop collection.",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.cyclePreviousCollection(_:))
        )

        let applyButton = NSButton(
            title: "Apply Collection",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.applyConfiguration(_:))
        )
        applyButton.bezelStyle = .rounded
        applyButton.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Apply Collection")
        applyButton.imagePosition = .imageLeading
        applyButton.keyEquivalent = "\r"
        applyButton.toolTip = "Switch every display to the desktop assigned by this collection."

        let nextButton = toolbarButton(
            symbol: "chevron.right",
            toolTip: "Apply the next desktop collection.",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.cycleNextCollection(_:))
        )

        actions.addArrangedSubview(previousButton)
        actions.addArrangedSubview(applyButton)
        actions.addArrangedSubview(nextButton)
        detailStack.addArrangedSubview(actions)
        contentRow.addArrangedSubview(detailStack)

        return makeTabContainer(stack)
    }

    func makeCollectionTable() -> NSView {
        app.settingsUI.collections.tableView = NSTableView()
        app.settingsUI.collections.tableView.delegate = app.collectionsController
        app.settingsUI.collections.tableView.dataSource = app.collectionsController
        app.settingsUI.collections.tableView.allowsMultipleSelection = false
        app.settingsUI.collections.tableView.usesAlternatingRowBackgroundColors = false
        app.settingsUI.collections.tableView.style = .fullWidth
        app.settingsUI.collections.tableView.rowHeight = 32
        app.settingsUI.collections.tableView.registerForDraggedTypes([AppCoordinator.collectionPasteboardType])
        app.settingsUI.collections.tableView.setDraggingSourceOperationMask(.move, forLocal: true)
        app.settingsUI.collections.tableView.target = app.collectionsController
        app.settingsUI.collections.tableView.doubleAction = #selector(CollectionsController.editSelectedCollectionName(_:))

        let nameColumn = NSTableColumn(identifier: AppCoordinator.collectionNameColumnID)
        nameColumn.title = "Collection"
        nameColumn.width = 190
        nameColumn.minWidth = 150
        app.settingsUI.collections.tableView.addTableColumn(nameColumn)

        let desktopsColumn = NSTableColumn(identifier: AppCoordinator.collectionDesktopsColumnID)
        desktopsColumn.title = "Desktop Set"
        desktopsColumn.width = 160
        desktopsColumn.minWidth = 130
        app.settingsUI.collections.tableView.addTableColumn(desktopsColumn)

        let scrollView = NSScrollView()
        scrollView.documentView = app.settingsUI.collections.tableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.widthAnchor.constraint(equalToConstant: 390).isActive = true
        scrollView.heightAnchor.constraint(equalToConstant: 360).isActive = true
        return scrollView
    }

    private func toolbarButton(
        symbol: String,
        toolTip: String,
        target: AnyObject,
        action: Selector
    ) -> NSButton {
        let button = DesktopCollectionsButton(title: "", target: target, action: action)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)
        button.imagePosition = .imageOnly
        button.bezelStyle = .texturedRounded
        button.toolTip = toolTip
        button.widthAnchor.constraint(equalToConstant: 30).isActive = true
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return button
    }
}
