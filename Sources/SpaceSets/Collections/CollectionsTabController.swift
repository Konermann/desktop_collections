import AppKit
import Foundation

final class CollectionsTabController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func makeCollectionsTab() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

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

        let controls = NSStackView()
        controls.orientation = .horizontal
        controls.alignment = .centerY
        controls.spacing = 8

        let addButton = NSButton(
            title: "+",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.addConfiguration(_:))
        )
        addButton.bezelStyle = .rounded
        addButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
        addButton.toolTip = "Add a desktop collection. Uses the next default monitor-owned mapping when available, otherwise copies the selected collection."

        let removeButton = NSButton(
            title: "-",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.removeConfiguration(_:))
        )
        removeButton.bezelStyle = .rounded
        removeButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
        removeButton.toolTip = "Delete the selected desktop collection."

        let renameButton = SpaceSetsButton(
            title: "Rename",
            target: app.collectionsController,
            action: #selector(CollectionsController.renameSelectedCollection(_:))
        )
        renameButton.bezelStyle = .rounded
        renameButton.toolTip = "Rename the selected desktop collection."

        let refreshButton = NSButton(
            title: "Rescan Displays",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.refreshDisplays(_:))
        )
        refreshButton.bezelStyle = .rounded
        refreshButton.toolTip = "Rescan connected displays and add missing display rows to every collection."

        let resetButton = NSButton(
            title: "Reset Desktops",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.resetCollectionDesktopNumbers(_:))
        )
        resetButton.bezelStyle = .rounded
        resetButton.toolTip = "Reset every collection's desktop numbers from the current collection count. With four collections, display one gets 1-4, display two gets 5-8, and so on."

        controls.addArrangedSubview(addButton)
        controls.addArrangedSubview(removeButton)
        controls.addArrangedSubview(renameButton)
        controls.addArrangedSubview(refreshButton)
        controls.addArrangedSubview(resetButton)
        collectionStack.addArrangedSubview(controls)

        collectionStack.addArrangedSubview(makeCollectionTable())
        contentRow.addArrangedSubview(collectionStack)

        let detailStack = NSStackView()
        detailStack.orientation = .vertical
        detailStack.alignment = .leading
        detailStack.spacing = 10
        detailStack.addArrangedSubview(sectionTitle("Selected Collection"))

        app.settingsUI.collections.monitorStack = NSStackView()
        app.settingsUI.collections.monitorStack.orientation = .vertical
        app.settingsUI.collections.monitorStack.alignment = .leading
        app.settingsUI.collections.monitorStack.spacing = 7
        detailStack.addArrangedSubview(app.settingsUI.collections.monitorStack)
        detailStack.addArrangedSubview(app.linkRoutingController.makeCollectionBrowserRow())

        let actions = NSStackView()
        actions.orientation = .horizontal
        actions.alignment = .centerY
        actions.spacing = 8

        let saveButton = NSButton(
            title: "Save",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.saveConfiguration(_:))
        )
        saveButton.bezelStyle = .rounded
        saveButton.toolTip = "Save the selected collection's desktop numbers and the shortcut settings."

        let previousButton = NSButton(
            title: "Previous",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.cyclePreviousCollection(_:))
        )
        previousButton.bezelStyle = .rounded
        previousButton.toolTip = "Switch to the previous collection using the configured previous shortcut."

        let applyButton = NSButton(
            title: "Apply",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.applyConfiguration(_:))
        )
        applyButton.bezelStyle = .rounded
        applyButton.keyEquivalent = "\r"
        applyButton.toolTip = "Switch displays to the selected collection without changing the collection order."

        let nextButton = NSButton(
            title: "Next",
            target: app.collectionActionsController,
            action: #selector(CollectionActionsController.cycleNextCollection(_:))
        )
        nextButton.bezelStyle = .rounded
        nextButton.toolTip = "Switch to the next collection using the configured next shortcut."

        actions.addArrangedSubview(saveButton)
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
        app.settingsUI.collections.tableView.usesAlternatingRowBackgroundColors = true
        app.settingsUI.collections.tableView.rowHeight = 26
        app.settingsUI.collections.tableView.registerForDraggedTypes([AppCoordinator.collectionPasteboardType])
        app.settingsUI.collections.tableView.setDraggingSourceOperationMask(.move, forLocal: true)
        app.settingsUI.collections.tableView.target = app.collectionsController
        app.settingsUI.collections.tableView.doubleAction = #selector(CollectionsController.editSelectedCollectionName(_:))

        let nameColumn = NSTableColumn(identifier: AppCoordinator.collectionNameColumnID)
        nameColumn.title = "Name"
        nameColumn.width = 170
        nameColumn.minWidth = 130
        app.settingsUI.collections.tableView.addTableColumn(nameColumn)

        let desktopsColumn = NSTableColumn(identifier: AppCoordinator.collectionDesktopsColumnID)
        desktopsColumn.title = "Desktops"
        desktopsColumn.width = 110
        desktopsColumn.minWidth = 90
        app.settingsUI.collections.tableView.addTableColumn(desktopsColumn)

        let scrollView = NSScrollView()
        scrollView.documentView = app.settingsUI.collections.tableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.widthAnchor.constraint(equalToConstant: 310).isActive = true
        scrollView.heightAnchor.constraint(equalToConstant: 310).isActive = true
        return scrollView
    }
}
