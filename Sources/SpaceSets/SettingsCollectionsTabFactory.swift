import AppKit
import Foundation

extension AppCoordinator {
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

    let addButton = NSButton(title: "+", target: self, action: #selector(addConfiguration(_:)))
    addButton.bezelStyle = .rounded
    addButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
    addButton.toolTip = "Add a desktop collection. Uses the next default monitor-owned mapping when available, otherwise copies the selected collection."

    let removeButton = NSButton(title: "-", target: self, action: #selector(removeConfiguration(_:)))
    removeButton.bezelStyle = .rounded
    removeButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
    removeButton.toolTip = "Delete the selected desktop collection."

    let renameButton = SpaceSetsButton(title: "Rename", target: self, action: #selector(renameSelectedCollection(_:)))
    renameButton.bezelStyle = .rounded
    renameButton.toolTip = "Rename the selected desktop collection."

    let refreshButton = NSButton(title: "Rescan Displays", target: self, action: #selector(refreshDisplays(_:)))
    refreshButton.bezelStyle = .rounded
    refreshButton.toolTip = "Rescan connected displays and add missing display rows to every collection."

    let resetButton = NSButton(title: "Reset Desktops", target: self, action: #selector(resetCollectionDesktopNumbers(_:)))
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

    settingsUI.collections.monitorStack = NSStackView()
    settingsUI.collections.monitorStack.orientation = .vertical
    settingsUI.collections.monitorStack.alignment = .leading
    settingsUI.collections.monitorStack.spacing = 7
    detailStack.addArrangedSubview(settingsUI.collections.monitorStack)

    let actions = NSStackView()
    actions.orientation = .horizontal
    actions.alignment = .centerY
    actions.spacing = 8

    let saveButton = NSButton(title: "Save", target: self, action: #selector(saveConfiguration(_:)))
    saveButton.bezelStyle = .rounded
    saveButton.toolTip = "Save the selected collection's desktop numbers and the shortcut settings."

    let previousButton = NSButton(title: "Previous", target: self, action: #selector(cyclePreviousCollection(_:)))
    previousButton.bezelStyle = .rounded
    previousButton.toolTip = "Switch to the previous collection using the configured previous shortcut."

    let applyButton = NSButton(title: "Apply", target: self, action: #selector(applyConfiguration(_:)))
    applyButton.bezelStyle = .rounded
    applyButton.keyEquivalent = "\r"
    applyButton.toolTip = "Switch displays to the selected collection without changing the collection order."

    let nextButton = NSButton(title: "Next", target: self, action: #selector(cycleNextCollection(_:)))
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
    settingsUI.collections.tableView = NSTableView()
    settingsUI.collections.tableView.delegate = self
    settingsUI.collections.tableView.dataSource = self
    settingsUI.collections.tableView.allowsMultipleSelection = false
    settingsUI.collections.tableView.usesAlternatingRowBackgroundColors = true
    settingsUI.collections.tableView.rowHeight = 26
    settingsUI.collections.tableView.registerForDraggedTypes([Self.collectionPasteboardType])
    settingsUI.collections.tableView.setDraggingSourceOperationMask(.move, forLocal: true)
    settingsUI.collections.tableView.target = self
    settingsUI.collections.tableView.doubleAction = #selector(editSelectedCollectionName(_:))

    let nameColumn = NSTableColumn(identifier: Self.collectionNameColumnID)
    nameColumn.title = "Name"
    nameColumn.width = 170
    nameColumn.minWidth = 130
    settingsUI.collections.tableView.addTableColumn(nameColumn)

    let desktopsColumn = NSTableColumn(identifier: Self.collectionDesktopsColumnID)
    desktopsColumn.title = "Desktops"
    desktopsColumn.width = 110
    desktopsColumn.minWidth = 90
    settingsUI.collections.tableView.addTableColumn(desktopsColumn)

    let scrollView = NSScrollView()
    scrollView.documentView = settingsUI.collections.tableView
    scrollView.hasVerticalScroller = true
    scrollView.borderType = .bezelBorder
    scrollView.widthAnchor.constraint(equalToConstant: 310).isActive = true
    scrollView.heightAnchor.constraint(equalToConstant: 310).isActive = true
    return scrollView
}
}
