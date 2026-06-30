import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
func buildWindow() {
    window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )
    window.title = "SpaceSets"
    window.minSize = NSSize(width: 900, height: 620)
    window.isReleasedWhenClosed = false
    window.center()

    let contentView = NSView()
    window.contentView = contentView

    let root = NSStackView()
    root.orientation = .vertical
    root.alignment = .leading
    root.spacing = 18
    root.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(root)

    NSLayoutConstraint.activate([
        root.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 22),
        root.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -22),
        root.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
        root.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -18)
    ])

    let tabView = makeSettingsTabView()
    root.addArrangedSubview(tabView)
    tabView.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    tabView.heightAnchor.constraint(greaterThanOrEqualToConstant: 560).isActive = true

    statusLabel = copyableLabel("")
    statusLabel.font = .systemFont(ofSize: 12)
    statusLabel.textColor = .secondaryLabelColor
    statusLabel.maximumNumberOfLines = 3
    statusLabel.lineBreakMode = .byWordWrapping
    statusLabel.translatesAutoresizingMaskIntoConstraints = false
    root.addArrangedSubview(statusLabel)
    statusLabel.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

    window.orderOut(nil)
}

func makeSettingsTabView() -> NSTabView {
    let tabView = NSTabView()
    tabView.translatesAutoresizingMaskIntoConstraints = false
    tabView.tabViewType = .topTabsBezelBorder

    for tab in SettingsTab.allCases {
        let item = NSTabViewItem(identifier: tab.rawValue)
        item.label = tab.title
        item.view = makeSettingsTabContent(for: tab)
        tabView.addTabViewItem(item)
    }

    return tabView
}

func makeSettingsTabContent(for tab: SettingsTab) -> NSView {
    switch tab {
    case .collections:
        return makeCollectionsTab()
    case .shortcuts:
        return makeShortcutsTab()
    case .appSwitcher:
        return makeAppSwitcherTab()
    case .spaces:
        return makeSpacesTab()
    }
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

    let addButton = NSButton(title: "+", target: self, action: #selector(addConfiguration(_:)))
    addButton.bezelStyle = .rounded
    addButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
    addButton.toolTip = "Add a desktop collection. Uses the next default monitor-owned mapping when available, otherwise copies the selected collection."

    let removeButton = NSButton(title: "-", target: self, action: #selector(removeConfiguration(_:)))
    removeButton.bezelStyle = .rounded
    removeButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
    removeButton.toolTip = "Delete the selected desktop collection."

    let refreshButton = NSButton(title: "Rescan Displays", target: self, action: #selector(refreshDisplays(_:)))
    refreshButton.bezelStyle = .rounded
    refreshButton.toolTip = "Rescan connected displays and add missing display rows to every collection."

    let resetButton = NSButton(title: "Reset Desktops", target: self, action: #selector(resetCollectionDesktopNumbers(_:)))
    resetButton.bezelStyle = .rounded
    resetButton.toolTip = "Reset every collection's desktop numbers from the current collection count. With four collections, display one gets 1-4, display two gets 5-8, and so on."

    controls.addArrangedSubview(addButton)
    controls.addArrangedSubview(removeButton)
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

    monitorStack = NSStackView()
    monitorStack.orientation = .vertical
    monitorStack.alignment = .leading
    monitorStack.spacing = 7
    detailStack.addArrangedSubview(monitorStack)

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

func makeShortcutsTab() -> NSView {
    let stack = makeTabStack()
    stack.addArrangedSubview(sectionTitle("Shortcuts"))
    stack.addArrangedSubview(makeShortcutSection())
    return makeTabContainer(stack)
}

func makeAppSwitcherTab() -> NSView {
    let stack = makeTabStack()
    stack.addArrangedSubview(sectionTitle("App Switcher"))
    stack.addArrangedSubview(makeSwitcherAssignmentSection())
    stack.addArrangedSubview(makeSwitcherBlocklistSection())
    return makeTabContainer(stack)
}

func makeCollectionTable() -> NSView {
    collectionTableView = NSTableView()
    collectionTableView.delegate = self
    collectionTableView.dataSource = self
    collectionTableView.allowsMultipleSelection = false
    collectionTableView.usesAlternatingRowBackgroundColors = true
    collectionTableView.rowHeight = 26
    collectionTableView.registerForDraggedTypes([Self.collectionPasteboardType])
    collectionTableView.setDraggingSourceOperationMask(.move, forLocal: true)
    collectionTableView.target = self
    collectionTableView.doubleAction = #selector(editSelectedCollectionName(_:))

    let nameColumn = NSTableColumn(identifier: Self.collectionNameColumnID)
    nameColumn.title = "Name"
    nameColumn.width = 170
    nameColumn.minWidth = 130
    collectionTableView.addTableColumn(nameColumn)

    let desktopsColumn = NSTableColumn(identifier: Self.collectionDesktopsColumnID)
    desktopsColumn.title = "Desktops"
    desktopsColumn.width = 110
    desktopsColumn.minWidth = 90
    collectionTableView.addTableColumn(desktopsColumn)

    let scrollView = NSScrollView()
    scrollView.documentView = collectionTableView
    scrollView.hasVerticalScroller = true
    scrollView.borderType = .bezelBorder
    scrollView.widthAnchor.constraint(equalToConstant: 310).isActive = true
    scrollView.heightAnchor.constraint(equalToConstant: 310).isActive = true
    return scrollView
}

func makeShortcutSection() -> NSView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7

    let previousRow = horizontalRow()
    previousShortcutField = shortcutField()
    previousShortcutField.toolTip = "Click, then press the shortcut that should switch to the previous collection."
    previousShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    previousShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    previousShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setShortcut(shortcut, forPrevious: true) ?? false
    }
    previousRow.addArrangedSubview(formLabel("Previous"))
    previousRow.addArrangedSubview(previousShortcutField)
    stack.addArrangedSubview(previousRow)

    let nextRow = horizontalRow()
    nextShortcutField = shortcutField()
    nextShortcutField.toolTip = "Click, then press the shortcut that should switch to the next collection."
    nextShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    nextShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    nextShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setShortcut(shortcut, forPrevious: false) ?? false
    }
    nextRow.addArrangedSubview(formLabel("Next"))
    nextRow.addArrangedSubview(nextShortcutField)
    stack.addArrangedSubview(nextRow)

    let showRow = horizontalRow()
    showShortcutField = shortcutField()
    showShortcutField.toolTip = "Click, then press the shortcut that should show or hide the SpaceSets window."
    showShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    showShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    showShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setShowShortcut(shortcut) ?? false
    }
    showRow.addArrangedSubview(formLabel("Show App"))
    showRow.addArrangedSubview(showShortcutField)
    stack.addArrangedSubview(showRow)

    let switcherRow = horizontalRow()
    windowSwitcherShortcutField = shortcutField()
    windowSwitcherShortcutField.toolTip = "Click, then press the shortcut that should open the SpaceSets window switcher."
    windowSwitcherShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    windowSwitcherShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    windowSwitcherShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setWindowSwitcherShortcut(shortcut) ?? false
    }
    switcherRow.addArrangedSubview(formLabel("Switcher"))
    switcherRow.addArrangedSubview(windowSwitcherShortcutField)
    stack.addArrangedSubview(switcherRow)

    let nativeRow = horizontalRow()
    nativeCommandTabShortcutField = shortcutField()
    nativeCommandTabShortcutField.toolTip = "Stored for a future native Cmd+Tab replacement. This shortcut is configurable but not active yet."
    nativeCommandTabShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    nativeCommandTabShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    nativeCommandTabShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setNativeCommandTabShortcut(shortcut) ?? false
    }
    nativeRow.addArrangedSubview(formLabel("Old Cmd+Tab"))
    nativeRow.addArrangedSubview(nativeCommandTabShortcutField)
    stack.addArrangedSubview(nativeRow)

    return stack
}

func makeSwitcherBlocklistSection() -> NSView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7

    stack.addArrangedSubview(sectionTitle("Hidden Switcher Apps"))

    let pickerRow = horizontalRow()
    switcherBlocklistPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    switcherBlocklistPopup.widthAnchor.constraint(equalToConstant: 250).isActive = true
    switcherBlocklistPopup.toolTip = "Choose one of the currently visible switcher apps to hide from the SpaceSets app switcher."

    switcherBlocklistAddButton = NSButton(title: "Hide App", target: self, action: #selector(addSelectedSwitcherBlockedApp(_:)))
    switcherBlocklistAddButton.bezelStyle = .rounded
    switcherBlocklistAddButton.toolTip = "Add the selected app to the switcher blocklist."

    let refreshButton = NSButton(title: "Refresh Apps", target: self, action: #selector(refreshSwitcherBlocklistOptions(_:)))
    refreshButton.bezelStyle = .rounded
    refreshButton.toolTip = "Rescan the apps currently available to the SpaceSets switcher."

    pickerRow.addArrangedSubview(switcherBlocklistPopup)
    pickerRow.addArrangedSubview(switcherBlocklistAddButton)
    pickerRow.addArrangedSubview(refreshButton)
    stack.addArrangedSubview(pickerRow)

    switcherBlocklistStack = NSStackView()
    switcherBlocklistStack.orientation = .vertical
    switcherBlocklistStack.alignment = .leading
    switcherBlocklistStack.spacing = 4
    stack.addArrangedSubview(switcherBlocklistStack)

    return stack
}

func makeSwitcherAssignmentSection() -> NSView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 7

    stack.addArrangedSubview(sectionTitle("Switcher App Collections"))

    let pickerRow = horizontalRow()
    switcherAssignmentAppPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    switcherAssignmentAppPopup.widthAnchor.constraint(equalToConstant: 220).isActive = true
    switcherAssignmentAppPopup.toolTip = "Choose a currently running app to add to a switcher collection. The same app can be assigned to multiple collections."

    switcherAssignmentAddButton = NSButton(title: "Add", target: self, action: #selector(addSelectedSwitcherAssignedApp(_:)))
    switcherAssignmentAddButton.bezelStyle = .rounded
    switcherAssignmentAddButton.toolTip = "Add the selected app to every checked switcher collection."

    switcherAssignmentToggleAllButton = NSButton(title: "Toggle All", target: self, action: #selector(toggleAllSwitcherAssignmentCollections(_:)))
    switcherAssignmentToggleAllButton.bezelStyle = .rounded
    switcherAssignmentToggleAllButton.toolTip = "Toggle all collection checkboxes for the currently selected app assignment."

    let refreshButton = NSButton(title: "Refresh Apps", target: self, action: #selector(refreshSwitcherAssignmentOptions(_:)))
    refreshButton.bezelStyle = .rounded
    refreshButton.toolTip = "Rescan currently running apps available for switcher collection assignment."

    pickerRow.addArrangedSubview(switcherAssignmentAppPopup)
    pickerRow.addArrangedSubview(switcherAssignmentAddButton)
    pickerRow.addArrangedSubview(switcherAssignmentToggleAllButton)
    pickerRow.addArrangedSubview(refreshButton)
    stack.addArrangedSubview(pickerRow)

    switcherAssignmentCollectionStack = NSStackView()
    switcherAssignmentCollectionStack.orientation = .horizontal
    switcherAssignmentCollectionStack.alignment = .centerY
    switcherAssignmentCollectionStack.spacing = 10
    stack.addArrangedSubview(switcherAssignmentCollectionStack)

    switcherAssignmentStack = NSStackView()
    switcherAssignmentStack.orientation = .vertical
    switcherAssignmentStack.alignment = .leading
    switcherAssignmentStack.spacing = 4
    stack.addArrangedSubview(switcherAssignmentStack)

    return stack
}

}
