import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement
import SwiftUI

extension AppDelegate {
func makeSettingsTabContent(for tab: SettingsTab) -> NSView {
    switch tab {
    case .collections:
        return makeCollectionsTab()
    case .shortcuts:
        return makeShortcutsTab()
    case .appSwitcher:
        return makeAppSwitcherTab()
    case .settings:
        return makeSettingsTab()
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

    let assignmentSection = makeSwitcherAssignmentSection()
    stack.addArrangedSubview(assignmentSection)
    assignmentSection.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

    let blocklistSection = makeSwitcherBlocklistSection()
    stack.addArrangedSubview(blocklistSection)
    return makeTabContainer(stack)
}

func makeSettingsTab() -> NSView {
    let stack = makeTabStack()
    stack.addArrangedSubview(sectionTitle("Settings"))

    startAtLoginCheckbox = settingsSwitch(target: self, action: #selector(toggleStartAtLogin(_:)))
    stack.addArrangedSubview(switchRow(
        "Start SpaceSets at Login",
        switchControl: startAtLoginCheckbox,
        toolTip: "Add or remove SpaceSets from macOS Login Items."
    ))

    switcherAutoHighlightCheckbox = settingsSwitch(target: self, action: #selector(toggleSwitcherAutoHighlight(_:)))
    switcherAutoHighlightCheckbox.state = isSwitcherAutoHighlightEnabled ? .on : .off
    stack.addArrangedSubview(switchRow(
        "Auto Highlight Selected App",
        switchControl: switcherAutoHighlightCheckbox,
        toolTip: "When enabled, moving through the tab switcher previews the selected app in the background. Off by default."
    ))

    switcherApplyCollectionWhileBrowsingCheckbox = settingsSwitch(
        target: self,
        action: #selector(toggleSwitcherApplyCollectionWhileBrowsing(_:))
    )
    switcherApplyCollectionWhileBrowsingCheckbox.state = shouldApplySwitcherCollectionWhileBrowsing ? .on : .off
    stack.addArrangedSubview(switchRow(
        "Apply Collections While Browsing Switcher",
        switchControl: switcherApplyCollectionWhileBrowsingCheckbox,
        toolTip: "When enabled, Up and Down in the tab switcher immediately switch desktops. Off by default; otherwise Up and Down only choose a collection until you activate an app."
    ))

    let everywhereRow = horizontalRow()
    let everywhereLabel = copyableLabel("Everywhere Apps")
    everywhereLabel.widthAnchor.constraint(equalToConstant: 150).isActive = true
    switcherEverywhereAppsDisplayModePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    switcherEverywhereAppsDisplayModePopup.widthAnchor.constraint(equalToConstant: 230).isActive = true
    for mode in SwitcherEverywhereAppsDisplayMode.allCases {
        switcherEverywhereAppsDisplayModePopup.addItem(withTitle: mode.title)
        switcherEverywhereAppsDisplayModePopup.lastItem?.representedObject = mode.rawValue
    }
    switcherEverywhereAppsDisplayModePopup.target = self
    switcherEverywhereAppsDisplayModePopup.action = #selector(changeSwitcherEverywhereAppsDisplayMode(_:))
    switcherEverywhereAppsDisplayModePopup.selectItem(withTitle: currentSwitcherEverywhereAppsDisplayMode.title)
    switcherEverywhereAppsDisplayModePopup.toolTip = "Choose whether apps assigned to Every Collection are hidden, repeated in normal rows, or shown as a separate top row in the tab switcher."
    everywhereRow.addArrangedSubview(everywhereLabel)
    everywhereRow.addArrangedSubview(switcherEverywhereAppsDisplayModePopup)
    stack.addArrangedSubview(everywhereRow)

    switcherReopenRunningAppsWithoutWindowsCheckbox = settingsSwitch(
        target: self,
        action: #selector(toggleSwitcherReopenRunningAppsWithoutWindows(_:))
    )
    switcherReopenRunningAppsWithoutWindowsCheckbox.state = shouldReopenRunningAppsWithoutWindows ? .on : .off
    stack.addArrangedSubview(switchRow(
        "Reopen Running Apps Without Visible Windows",
        switchControl: switcherReopenRunningAppsWithoutWindowsCheckbox,
        toolTip: "When enabled, selecting a running app with no visible normal window sends an open/reopen request instead of only activating it. On by default."
    ))

    let restartButton = NSButton(title: "Restart SpaceSets", target: self, action: #selector(restartSpaceSets(_:)))
    restartButton.bezelStyle = .rounded
    restartButton.toolTip = "Quit and reopen SpaceSets. Useful after local development builds."
    stack.addArrangedSubview(restartButton)

    stack.addArrangedSubview(sectionTitle("Diagnostics"))
    let logPath = copyableLabel(SpaceSetsDebugLog.shared.url.path)
    logPath.font = .systemFont(ofSize: 11)
    logPath.textColor = .secondaryLabelColor
    logPath.lineBreakMode = .byTruncatingMiddle
    logPath.maximumNumberOfLines = 2
    stack.addArrangedSubview(logPath)

    let diagnosticsRow = horizontalRow()
    let copyLogButton = SpaceSetsButton(title: "Copy Debug Log", target: self, action: #selector(copyDebugLog(_:)))
    copyLogButton.bezelStyle = .rounded
    copyLogButton.toolTip = "Copy SpaceSets debug.log to the clipboard."
    let revealLogButton = SpaceSetsButton(title: "Reveal Debug Log", target: self, action: #selector(revealDebugLog(_:)))
    revealLogButton.bezelStyle = .rounded
    revealLogButton.toolTip = "Open Finder at the SpaceSets debug.log file."
    let clearLogButton = SpaceSetsButton(title: "Clear Debug Log", target: self, action: #selector(clearDebugLog(_:)))
    clearLogButton.bezelStyle = .rounded
    clearLogButton.toolTip = "Clear the SpaceSets debug.log file."
    diagnosticsRow.addArrangedSubview(copyLogButton)
    diagnosticsRow.addArrangedSubview(revealLogButton)
    diagnosticsRow.addArrangedSubview(clearLogButton)
    stack.addArrangedSubview(diagnosticsRow)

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

    let restoreRow = horizontalRow()
    restoreShortcutField = shortcutField()
    restoreShortcutField.toolTip = "Click, then press the shortcut that should restore the selected collection's assigned desktops."
    restoreShortcutField.onBeginRecording = { [weak self] in
        self?.unregisterHotKeys()
    }
    restoreShortcutField.onEndRecording = { [weak self] in
        self?.registerHotKeys()
        self?.refreshShortcutFields()
    }
    restoreShortcutField.onShortcutChanged = { [weak self] shortcut in
        self?.setRestoreShortcut(shortcut) ?? false
    }
    restoreRow.addArrangedSubview(formLabel("Restore"))
    restoreRow.addArrangedSubview(restoreShortcutField)
    stack.addArrangedSubview(restoreRow)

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
    stack.translatesAutoresizingMaskIntoConstraints = false

    stack.addArrangedSubview(sectionTitle("Switcher App Collections"))

    let controlsRow = horizontalRow()
    switcherAssignmentToggleAllButton = NSButton(title: "Toggle All", target: self, action: #selector(toggleAllSwitcherAssignmentCollections(_:)))
    switcherAssignmentToggleAllButton.bezelStyle = .rounded
    switcherAssignmentToggleAllButton.toolTip = "Toggle all collection targets for the next app you add. If Every Collection is checked, it takes precedence."

    switcherAssignmentAddHighlightedButton = NSButton(title: "Add Highlighted", target: self, action: #selector(addHighlightedSwitcherAssignmentApps(_:)))
    switcherAssignmentAddHighlightedButton.bezelStyle = .rounded
    switcherAssignmentAddHighlightedButton.toolTip = "Add all highlighted apps to the checked collection targets."

    switcherAssignmentClearHighlightsButton = NSButton(title: "Clear Highlights", target: self, action: #selector(clearHighlightedSwitcherAssignmentApps(_:)))
    switcherAssignmentClearHighlightsButton.bezelStyle = .rounded
    switcherAssignmentClearHighlightsButton.toolTip = "Remove all app highlights in this section."

    let refreshButton = NSButton(title: "Refresh Apps", target: self, action: #selector(refreshSwitcherAssignmentOptions(_:)))
    refreshButton.bezelStyle = .rounded
    refreshButton.toolTip = "Rescan currently running apps available for switcher collection assignment."

    controlsRow.addArrangedSubview(switcherAssignmentToggleAllButton)
    controlsRow.addArrangedSubview(switcherAssignmentAddHighlightedButton)
    controlsRow.addArrangedSubview(switcherAssignmentClearHighlightsButton)
    controlsRow.addArrangedSubview(refreshButton)
    stack.addArrangedSubview(controlsRow)

    switcherAssignmentCollectionStack = NSStackView()
    switcherAssignmentCollectionStack.orientation = .horizontal
    switcherAssignmentCollectionStack.alignment = .centerY
    switcherAssignmentCollectionStack.spacing = 10
    stack.addArrangedSubview(switcherAssignmentCollectionStack)

    switcherAssignmentCandidateGrid = SwitcherAppGridView()
    switcherAssignmentCandidateGrid.emptyMessage = "No running apps available."
    stack.addArrangedSubview(switcherAssignmentCandidateGrid)
    switcherAssignmentCandidateGrid.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

    switcherAssignmentStack = NSStackView()
    switcherAssignmentStack.orientation = .vertical
    switcherAssignmentStack.alignment = .leading
    switcherAssignmentStack.spacing = 12
    stack.addArrangedSubview(switcherAssignmentStack)
    switcherAssignmentStack.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

    return stack
}
}
