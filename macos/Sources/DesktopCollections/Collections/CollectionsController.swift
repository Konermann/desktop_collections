import AppKit
import Foundation

final class CollectionsController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private unowned let app: AppCoordinator
    private var isRefreshingSelection = false
    private var editingCollectionNameRow: Int?
    private var isPreparingCollectionNameEdit = false
    /// The collection in the desktop fields. While the settings are closed, it can differ from the selected one.
    private var shownConfigurationID: UUID?
    private var changedField: NSTextField?

    init(app: AppCoordinator) {
        self.app = app
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        app.settings.configurations.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard app.settings.configurations.indices.contains(row),
              let tableColumn else {
            return nil
        }

        let identifier = tableColumn.identifier
        let textField: NSTextField
        if identifier == AppCoordinator.collectionNameColumnID {
            textField = tableView.makeView(withIdentifier: identifier, owner: self) as? CollectionNameTextField ??
                CollectionNameTextField()
        } else {
            textField = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField ?? NSTextField()
        }
        textField.identifier = identifier
        textField.isBordered = false
        textField.drawsBackground = false
        textField.lineBreakMode = .byTruncatingTail
        textField.isSelectable = true
        textField.tag = row

        let configuration = app.settings.configurations[row]
        if identifier == AppCoordinator.collectionNameColumnID {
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
        let clickedRow = app.settingsUI.collections.tableView.clickedRow
        let row = app.settings.configurations.indices.contains(clickedRow) ?
            clickedRow :
            app.settingsUI.collections.tableView.selectedRow
        editCollectionName(at: row)
    }

    func editCollectionName(at row: Int) {
        guard app.settings.configurations.indices.contains(row) else {
            return
        }

        app.settingsUI.collections.tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        editingCollectionNameRow = row
        isPreparingCollectionNameEdit = true
        app.settingsUI.collections.tableView.reloadData(
            forRowIndexes: IndexSet(integer: row),
            columnIndexes: IndexSet(integer: 0)
        )

        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.editingCollectionNameRow == row,
                  let field = self.app.settingsUI.collections.tableView.view(
                    atColumn: 0,
                    row: row,
                    makeIfNecessary: true
                  ) as? NSTextField else {
                self?.isPreparingCollectionNameEdit = false
                return
            }

            field.isEditable = true
            field.isSelectable = true
            field.delegate = self
            self.app.window?.makeFirstResponder(field)
            field.selectText(nil)
            self.isPreparingCollectionNameEdit = false
        }
    }

    @objc func renameSelectedCollection(_ sender: Any?) {
        let row: Int
        if app.settings.configurations.indices.contains(app.settingsUI.collections.tableView.selectedRow) {
            row = app.settingsUI.collections.tableView.selectedRow
        } else if let selectedConfigurationIndex {
            row = selectedConfigurationIndex
        } else {
            row = 0
        }

        guard app.settings.configurations.indices.contains(row) else {
            app.setStatus("Select a collection to rename.", isError: true)
            return
        }

        editCollectionName(at: row)
    }

    func selectCollectionRow(_ row: Int) {
        guard app.settings.configurations.indices.contains(row) else {
            return
        }

        let wasSelected = app.settingsUI.collections.tableView.selectedRow == row
        app.settingsUI.collections.tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        if wasSelected {
            selectCollection(at: row)
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isRefreshingSelection else {
            return
        }

        selectCollection(at: app.settingsUI.collections.tableView.selectedRow)
    }

    func selectCollection(at row: Int) {
        commitEditing()
        do {
            _ = try app.settingsService.selectConfiguration(at: row)
        } catch {
            return
        }

        app.saveSettings()
        rebuildMonitorRows()
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        let item = NSPasteboardItem()
        item.setString(String(row), forType: AppCoordinator.collectionPasteboardType)
        return item
    }

    func tableView(
        _ tableView: NSTableView,
        validateDrop info: NSDraggingInfo,
        proposedRow row: Int,
        proposedDropOperation dropOperation: NSTableView.DropOperation
    ) -> NSDragOperation {
        tableView.setDropRow(row, dropOperation: .above)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let value = info.draggingPasteboard.string(forType: AppCoordinator.collectionPasteboardType),
              let sourceRow = Int(value),
              app.settings.configurations.indices.contains(sourceRow) else {
            return false
        }

        commitEditing()

        let movedConfiguration: DesktopConfiguration
        do {
            movedConfiguration = try app.settingsService.moveConfiguration(from: sourceRow, to: row)
        } catch {
            return false
        }

        app.saveSettings()
        refreshAll()
        app.setStatus("Moved \(movedConfiguration.name).")
        return true
    }

    /// AppKit calls this for the first change, not when a field gets the focus.
    func controlTextDidBeginEditing(_ notification: Notification) {
        changedField = notification.object as? NSTextField
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else {
            return
        }

        if field.identifier == AppCoordinator.collectionNameColumnID {
            if isPreparingCollectionNameEdit {
                return
            }

            editingCollectionNameRow = nil
            field.isEditable = false
            renameCollection(from: field)
            return
        }

        if field === changedField {
            changedField = nil
            save(field)
        }
    }

    /// Never saves the other fields. They are not refreshed while the settings are closed, so they could
    /// overwrite newer values.
    private func save(_ field: NSTextField) {
        let fields = app.settingsUI.collections
        func displayID(in fields: [String: NSTextField]) -> String? {
            fields.first { $0.value === field }?.key
        }
        if let displayID = displayID(in: fields.desktopFields) {
            if let index = shownConfigurationIndex,
               let number = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) {
                try? app.settingsService.updateDesktopAssignment(
                    configurationIndex: index,
                    displayID: displayID,
                    desktopNumber: number
                )
            }
        } else if let displayID = displayID(in: fields.monitorNameFields) {
            app.settingsService.setMonitorName(field.stringValue, displayID: displayID)
        } else if displayID(in: fields.desktopNameFields) != nil {
            app.settingsService.setDesktopName(field.stringValue, desktopNumber: field.tag)
        } else {
            return
        }
        app.saveSettings()
        app.invalidateSwitcherPlacementStatusCache()
        reloadCollectionTable()
        rebuildMonitorRows()
    }

    /// Does nothing while the settings are closed. Opening them refreshes the selected tab.
    func refreshAll() {
        guard app.window?.isVisible == true,
              app.settingsUI.collections.tableView != nil,
              app.settingsUI.collections.monitorStack != nil else {
            return
        }

        app.systemController.refreshStartAtLoginMenuItem()
        app.shortcutSettingsController.refreshShortcutFields()
        app.switcherCoordinator.optionsController.refreshCollectionBrowsingControl()
        app.switcherCoordinator.optionsController.refreshViewerSharedAppsControl()
        app.switcherCoordinator.optionsController.refreshReopenWithoutWindowsControl()
        refreshCollectionsTabControls()
        if app.settingsWindowCoordinator.isSelectedSettingsTab(.appSwitcher) {
            app.switcherCoordinator.assignmentControlsController.refreshSwitcherBlocklistControls()
            app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
        }
    }

    func refreshCollectionsTabControls() {
        guard app.settingsUI.collections.tableView != nil,
              app.settingsUI.collections.monitorStack != nil else {
            return
        }

        reloadCollectionTable()
        isRefreshingSelection = true
        if let index = app.settingsService.ensureSelectedConfiguration() {
            app.settingsUI.collections.tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        } else {
            app.settingsUI.collections.tableView.selectRowIndexes(IndexSet(), byExtendingSelection: false)
        }
        isRefreshingSelection = false

        rebuildMonitorRows()
    }

    func rebuildMonitorRows() {
        guard app.settingsUI.collections.monitorStack != nil else {
            return
        }
        if changedField != nil {
            commitEditing()
        }

        for subview in app.settingsUI.collections.monitorStack.arrangedSubviews {
            app.settingsUI.collections.monitorStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        app.settingsUI.collections.desktopFields.removeAll()
        app.settingsUI.collections.monitorNameFields.removeAll()
        app.settingsUI.collections.desktopNameFields.removeAll()
        app.settingsUI.collections.monitorStackHeightConstraint?.constant = 0
        app.settingsUI.collections.assignmentTitleLabel?.stringValue = "Desktop Assignment"

        shownConfigurationID = selectedConfiguration?.id
        guard let configuration = selectedConfiguration else {
            return
        }
        app.settingsUI.collections.assignmentTitleLabel.stringValue =
            "Desktop Assignment: \(configuration.name)"

        for (index, display) in app.displays.enumerated() {
            let displayStack = intrinsicHeightVerticalStack(spacing: 5)

            let monitorRow = horizontalRow()
            let label = monitorIdentifierView(display: display, index: index)

            let monitorNameField = singleLineTextField(
                app.workspaceNaming.customMonitorName(for: display.id) ?? "",
                width: 250
            )
            monitorNameField.placeholderString = display.name
            monitorNameField.identifier = NSUserInterfaceItemIdentifier("monitor-name:\(display.id)")
            monitorNameField.target = app.collectionActionsController
            monitorNameField.action = #selector(CollectionActionsController.saveConfiguration(_:))
            monitorNameField.delegate = self
            monitorNameField.toolTip = "Custom monitor name. Leave empty to use the macOS display name: \(display.name)."
            monitorRow.addArrangedSubview(label)
            monitorRow.addArrangedSubview(monitorNameField)
            displayStack.addArrangedSubview(monitorRow)

            let desktopField = NSTextField(string: String(configuration.assignments[display.id] ?? index + 1))
            desktopField.identifier = NSUserInterfaceItemIdentifier(display.id)
            desktopField.alignment = .center
            desktopField.target = app.collectionActionsController
            desktopField.action = #selector(CollectionActionsController.saveConfiguration(_:))
            desktopField.delegate = self
            desktopField.toolTip = "Desktop number to switch this display to when the selected collection is applied."
            desktopField.widthAnchor.constraint(equalToConstant: 56).isActive = true

            let formatter = NumberFormatter()
            formatter.allowsFloats = false
            formatter.minimum = 1
            formatter.maximum = 20
            desktopField.formatter = formatter

            let stepper = NSStepper()
            stepper.identifier = NSUserInterfaceItemIdentifier(display.id)
            stepper.minValue = 1
            stepper.maxValue = 20
            stepper.increment = 1
            stepper.integerValue = desktopField.integerValue
            stepper.target = self
            stepper.action = #selector(changeDesktopAssignment(_:))
            stepper.toolTip = desktopField.toolTip

            let desktopNumber = desktopField.integerValue
            let desktopNameField = singleLineTextField(
                app.workspaceNaming.customDesktopName(for: desktopNumber) ?? "",
                width: 150
            )
            desktopNameField.tag = desktopNumber
            desktopNameField.placeholderString = "Name D\(desktopNumber)"
            desktopNameField.identifier = NSUserInterfaceItemIdentifier("desktop-name:\(display.id)")
            desktopNameField.target = app.collectionActionsController
            desktopNameField.action = #selector(CollectionActionsController.saveConfiguration(_:))
            desktopNameField.delegate = self
            desktopNameField.toolTip = "Custom name for Desktop \(desktopNumber). This name is shared wherever D\(desktopNumber) appears."

            let desktopRow = horizontalRow()
            let indent = NSView()
            indent.widthAnchor.constraint(equalToConstant: 92).isActive = true
            desktopRow.addArrangedSubview(indent)
            desktopRow.addArrangedSubview(copyableLabel("Desktop"))
            desktopRow.addArrangedSubview(desktopField)
            desktopRow.addArrangedSubview(stepper)
            desktopRow.addArrangedSubview(desktopNameField)
            displayStack.addArrangedSubview(desktopRow)

            app.settingsUI.collections.monitorStack.addArrangedSubview(displayStack)
            app.settingsUI.collections.desktopFields[display.id] = desktopField
            app.settingsUI.collections.monitorNameFields[display.id] = monitorNameField
            app.settingsUI.collections.desktopNameFields[display.id] = desktopNameField
        }
        app.settingsUI.collections.monitorStackHeightConstraint.constant =
            arrangedContentHeight(app.settingsUI.collections.monitorStack)
        app.linkRoutingSettingsController.refreshCollectionOverrides()
    }

    @objc func changeDesktopAssignment(_ sender: NSStepper) {
        guard let displayID = sender.identifier?.rawValue,
              let field = app.settingsUI.collections.desktopFields[displayID],
              let configurationIndex = shownConfigurationIndex else {
            return
        }
        field.integerValue = sender.integerValue
        try? app.settingsService.updateDesktopAssignment(
            configurationIndex: configurationIndex,
            displayID: displayID,
            desktopNumber: sender.integerValue
        )
        app.saveSettings()
        reloadCollectionTable()
        rebuildMonitorRows()
    }

    func reloadDisplays(refreshSpaceCache: Bool = true) {
        app.spaceService.reloadDisplays()
        if refreshSpaceCache {
            app.refreshDesktopSpaceCache()
        }
    }

    var selectedConfigurationIndex: Int? {
        guard let selectedID = app.settings.selectedConfigurationID else {
            return nil
        }
        return app.settings.configurations.firstIndex(where: { $0.id == selectedID })
    }

    private var shownConfigurationIndex: Int? {
        app.settings.configurations.firstIndex { $0.id == shownConfigurationID }
    }

    var selectedConfiguration: DesktopConfiguration? {
        guard let index = selectedConfigurationIndex else {
            return nil
        }
        return app.settings.configurations[index]
    }

    func reloadCollectionTable() {
        guard app.settingsUI.collections.tableView != nil else {
            return
        }
        app.settingsUI.collections.tableView.reloadData()
    }

    func renameCollection(from field: NSTextField) {
        let row = field.tag
        guard app.settings.configurations.indices.contains(row) else {
            reloadCollectionTable()
            return
        }

        let requestedName = field.stringValue
        let trimmedName = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentName = app.settings.configurations[row].name
        guard !trimmedName.isEmpty else {
            reloadCollectionTable()
            app.setStatus("Collection names cannot be empty.", isError: true)
            return
        }
        guard trimmedName != currentName else {
            reloadCollectionTable()
            return
        }

        do {
            _ = try app.settingsService.renameConfiguration(at: row, to: requestedName)
        } catch {
            reloadCollectionTable()
            app.setStatus("Could not rename collection.", isError: true)
            return
        }
        app.saveSettings()
        reloadCollectionTable()
        rebuildMonitorRows()
        app.setStatus("Renamed collection.")
    }

    /// Ends the editing of a field, which saves it.
    func commitEditing() {
        app.window?.makeFirstResponder(nil)
    }

    func desktopSummary(for configuration: DesktopConfiguration) -> String {
        app.displays
            .compactMap { configuration.assignments[$0.id] }
            .map(app.workspaceNaming.desktopLabel)
            .joined(separator: "+")
    }

    func fullDesktopSummary(for configuration: DesktopConfiguration) -> String {
        app.displays
            .map { display in
                let desktopNumber = configuration.assignments[display.id] ?? 1
                return "\(app.workspaceNaming.monitorLabel(for: display, includeSystemNameForCustom: true)): " +
                    app.workspaceNaming.desktopLabel(desktopNumber)
            }
            .joined(separator: "\n")
    }

}
