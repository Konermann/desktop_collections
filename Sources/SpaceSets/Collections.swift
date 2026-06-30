import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

private final class CollectionNameTextField: NSTextField {
    var onSelectRow: ((Int) -> Void)?
    var onEditRow: ((Int) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if NSEvent.pressedMouseButtons != 0 {
            spacesetsDebugLog("collection name hitTest tag=\(tag) point=\(NSStringFromPoint(point)) bounds=\(NSStringFromRect(bounds))", category: "Collections")
        }
        return bounds.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        spacesetsDebugLog(
            "collection name mouseDown tag=\(tag) editable=\(isEditable) clickCount=\(event.clickCount) firstResponder=\(window?.firstResponder === self)",
            category: "Collections"
        )
        if isEditable {
            super.mouseDown(with: event)
            return
        }

        if event.clickCount >= 2 || window?.firstResponder !== self {
            onEditRow?(tag)
        } else {
            onSelectRow?(tag)
        }
    }
}

extension AppDelegate {
func numberOfRows(in tableView: NSTableView) -> Int {
    settings.configurations.count
}

func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    guard settings.configurations.indices.contains(row),
          let tableColumn else {
        return nil
    }

    let identifier = tableColumn.identifier
    let textField: NSTextField
    if identifier == Self.collectionNameColumnID {
        textField = tableView.makeView(withIdentifier: identifier, owner: self) as? CollectionNameTextField ?? CollectionNameTextField()
    } else {
        textField = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField ?? NSTextField()
    }
    textField.identifier = identifier
    textField.isBordered = false
    textField.drawsBackground = false
    textField.lineBreakMode = .byTruncatingTail
    textField.isSelectable = true
    textField.tag = row

    let configuration = settings.configurations[row]
    if identifier == Self.collectionNameColumnID {
        let isEditingName = editingCollectionNameRow == row
        textField.stringValue = configuration.name
        textField.isEditable = isEditingName
        textField.isSelectable = isEditingName
        textField.delegate = self
        textField.toolTip = "Double-click to rename. Drag the row to reorder collections."
        if let nameField = textField as? CollectionNameTextField {
            nameField.onSelectRow = { [weak self] selectedRow in
                self?.selectCollectionRow(selectedRow)
            }
            nameField.onEditRow = { [weak self] selectedRow in
                self?.editCollectionName(at: selectedRow)
            }
        }
    } else {
        textField.stringValue = desktopSummary(for: configuration)
        textField.isEditable = false
        textField.isSelectable = true
        textField.delegate = nil
        textField.toolTip = fullDesktopSummary(for: configuration)
    }

    return textField
}

@objc func editSelectedCollectionName(_ sender: Any?) {
    let clickedRow = collectionTableView.clickedRow
    let row = settings.configurations.indices.contains(clickedRow) ? clickedRow : collectionTableView.selectedRow
    spacesetsDebugLog("editSelectedCollectionName clickedRow=\(clickedRow) selectedRow=\(collectionTableView.selectedRow) resolvedRow=\(row)", category: "Collections")
    editCollectionName(at: row)
}

func editCollectionName(at row: Int) {
    guard settings.configurations.indices.contains(row) else {
        spacesetsDebugLog("editCollectionName ignored invalid row=\(row)", category: "Collections")
        return
    }

    spacesetsDebugLog("editCollectionName starting row=\(row) name=\(settings.configurations[row].name)", category: "Collections")
    collectionTableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    editingCollectionNameRow = row
    isPreparingCollectionNameEdit = true
    collectionTableView.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))

    DispatchQueue.main.async { [weak self] in
        guard let self,
              self.editingCollectionNameRow == row,
              let field = self.collectionTableView.view(
                atColumn: 0,
                row: row,
                makeIfNecessary: true
              ) as? NSTextField else {
            self?.isPreparingCollectionNameEdit = false
            spacesetsDebugLog("editCollectionName failed to obtain field row=\(row)", category: "Collections")
            return
        }

        field.isEditable = true
        field.isSelectable = true
        field.delegate = self
        self.window?.makeFirstResponder(field)
        field.selectText(nil)
        self.isPreparingCollectionNameEdit = false
        spacesetsDebugLog("editCollectionName installed editor row=\(row) firstResponder=\(self.window?.firstResponder === field)", category: "Collections")
    }
}

@objc func renameSelectedCollection(_ sender: Any?) {
    spacesetsDebugLog(
        "rename button action selectedRow=\(collectionTableView.selectedRow) selectedConfigIndex=\(selectedConfigurationIndex.map(String.init) ?? "<nil>")",
        category: "Collections"
    )
    let row: Int
    if settings.configurations.indices.contains(collectionTableView.selectedRow) {
        row = collectionTableView.selectedRow
    } else if let selectedConfigurationIndex {
        row = selectedConfigurationIndex
    } else {
        row = 0
    }

    guard settings.configurations.indices.contains(row) else {
        setStatus("Select a collection to rename.", isError: true)
        return
    }

    editCollectionName(at: row)
}

func selectCollectionRow(_ row: Int) {
    guard settings.configurations.indices.contains(row) else {
        spacesetsDebugLog("selectCollectionRow ignored invalid row=\(row)", category: "Collections")
        return
    }

    spacesetsDebugLog("selectCollectionRow row=\(row) wasSelected=\(collectionTableView.selectedRow == row)", category: "Collections")
    let wasSelected = collectionTableView.selectedRow == row
    collectionTableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    if wasSelected {
        selectCollection(at: row)
    }
}

func tableViewSelectionDidChange(_ notification: Notification) {
    guard !isRefreshingSelection else {
        return
    }

    selectCollection(at: collectionTableView.selectedRow)
}

func selectCollection(at row: Int) {
    saveFieldsIntoSelectedConfiguration()
    guard settings.configurations.indices.contains(row) else {
        return
    }

    settings.selectedConfigurationID = settings.configurations[row].id
    store.save(settings)
    rebuildMonitorRows()
}

func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
    let item = NSPasteboardItem()
    item.setString(String(row), forType: Self.collectionPasteboardType)
    return item
}

func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
    tableView.setDropRow(row, dropOperation: .above)
    return .move
}

func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
    guard let value = info.draggingPasteboard.string(forType: Self.collectionPasteboardType),
          let sourceRow = Int(value),
          settings.configurations.indices.contains(sourceRow) else {
        return false
    }

    commitEditing()
    saveFieldsIntoSelectedConfiguration()

    let movedConfiguration = settings.configurations.remove(at: sourceRow)
    var destinationRow = row
    if sourceRow < destinationRow {
        destinationRow -= 1
    }
    destinationRow = max(0, min(destinationRow, settings.configurations.count))

    settings.configurations.insert(movedConfiguration, at: destinationRow)
    settings.selectedConfigurationID = movedConfiguration.id
    store.save(settings)
    refreshAll()
    setStatus("Moved \(movedConfiguration.name).")
    return true
}

func controlTextDidEndEditing(_ notification: Notification) {
    guard let field = notification.object as? NSTextField else {
        return
    }

    if field.identifier == Self.collectionNameColumnID {
        if isPreparingCollectionNameEdit {
            spacesetsDebugLog("ignored collection name end-edit while preparing editor row=\(field.tag)", category: "Collections")
            return
        }

        editingCollectionNameRow = nil
        field.isEditable = false
        renameCollection(from: field)
        return
    }

    if desktopFields.contains(where: { $0.value === field }) {
        saveFieldsIntoSelectedConfiguration()
        store.save(settings)
        reloadCollectionTable()
    }
}

func refreshAll() {
    let profiler = SpaceSetsProfiler(
        "SettingsWindow.refreshAll",
        metadata: "uiReady=\(collectionTableView != nil && monitorStack != nil) selectedTab=\(selectedSettingsTab()?.rawValue ?? "<none>")"
    )
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    refreshStartAtLoginMenuItem()
    guard collectionTableView != nil,
          monitorStack != nil else {
        profileResult = "result=no_ui"
        return
    }

    profiler.measure("refresh_common_controls") {
        refreshShortcutFields()
        refreshSwitcherAutoHighlightControl()
        refreshSwitcherCollectionBrowsingControl()
        refreshSwitcherViewerSharedAppsControl()
        refreshSwitcherReopenWithoutWindowsControl()
    }
    profiler.measure("refresh_collections_tab") {
        refreshCollectionsTabControls()
    }
    if isSelectedSettingsTab(.appSwitcher) {
        profiler.measure("refresh_app_switcher_tab") {
            refreshSwitcherBlocklistControls()
            refreshSwitcherAssignmentControls()
        }
    }
    profileResult = "result=ok selectedTab=\(selectedSettingsTab()?.rawValue ?? "<none>")"
}

func refreshCollectionsTabControls() {
    guard collectionTableView != nil,
          monitorStack != nil else {
        return
    }

    reloadCollectionTable()
    isRefreshingSelection = true
    if let selectedID = settings.selectedConfigurationID,
       let index = settings.configurations.firstIndex(where: { $0.id == selectedID }) {
        collectionTableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
    } else {
        settings.selectedConfigurationID = settings.configurations.first?.id
        collectionTableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    }
    isRefreshingSelection = false

    rebuildMonitorRows()
}

func rebuildMonitorRows() {
    guard monitorStack != nil else {
        return
    }

    for subview in monitorStack.arrangedSubviews {
        monitorStack.removeArrangedSubview(subview)
        subview.removeFromSuperview()
    }
    desktopFields.removeAll()

    guard let configuration = selectedConfiguration else {
        return
    }

    for (index, display) in displays.enumerated() {
        let row = horizontalRow()

        let label = monitorLabelView(for: display, index: index)

        let desktopField = NSTextField(string: String(configuration.assignments[display.id] ?? index + 1))
        desktopField.alignment = .right
        desktopField.target = self
        desktopField.action = #selector(saveConfiguration(_:))
        desktopField.delegate = self
        desktopField.toolTip = "Desktop number to switch this display to when the selected collection is applied."
        desktopField.widthAnchor.constraint(equalToConstant: 64).isActive = true

        row.addArrangedSubview(label)
        row.addArrangedSubview(formLabel("Desktop"))
        row.addArrangedSubview(desktopField)

        monitorStack.addArrangedSubview(row)
        desktopFields[display.id] = desktopField
    }
}

func reloadDisplays(refreshSpaceCache: Bool = true) {
    displays = NSScreen.screens.enumerated().map { index, screen in
        let fallbackName = "Display \(index + 1)"
        let name = screen.localizedName.isEmpty ? fallbackName : screen.localizedName
        return DisplayInfo(id: displayID(for: screen, fallbackIndex: index), name: name, frame: screen.frame)
    }
    if refreshSpaceCache {
        refreshDesktopSpaceCache()
    }
}

func displayID(for screen: NSScreen, fallbackIndex: Int) -> String {
    let key = NSDeviceDescriptionKey("NSScreenNumber")
    if let number = screen.deviceDescription[key] as? NSNumber {
        return number.stringValue
    }
    return "display-\(fallbackIndex + 1)"
}

var selectedConfigurationIndex: Int? {
    guard let selectedID = settings.selectedConfigurationID else {
        return nil
    }
    return settings.configurations.firstIndex(where: { $0.id == selectedID })
}

var selectedConfiguration: DesktopConfiguration? {
    guard let index = selectedConfigurationIndex else {
        return nil
    }
    return settings.configurations[index]
}

}
