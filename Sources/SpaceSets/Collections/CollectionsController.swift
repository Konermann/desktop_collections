import AppKit
import Foundation

final class CollectionsController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private unowned let app: AppCoordinator
    private var isRefreshingSelection = false
    private var editingCollectionNameRow: Int?
    private var isPreparingCollectionNameEdit = false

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
        spacesetsDebugLog(
            "editSelectedCollectionName clickedRow=\(clickedRow) selectedRow=\(app.settingsUI.collections.tableView.selectedRow) resolvedRow=\(row)",
            category: "Collections"
        )
        editCollectionName(at: row)
    }

    func editCollectionName(at row: Int) {
        guard app.settings.configurations.indices.contains(row) else {
            spacesetsDebugLog("editCollectionName ignored invalid row=\(row)", category: "Collections")
            return
        }

        spacesetsDebugLog(
            "editCollectionName starting row=\(row) name=\(app.settings.configurations[row].name)",
            category: "Collections"
        )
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
                spacesetsDebugLog("editCollectionName failed to obtain field row=\(row)", category: "Collections")
                return
            }

            field.isEditable = true
            field.isSelectable = true
            field.delegate = self
            self.app.window?.makeFirstResponder(field)
            field.selectText(nil)
            self.isPreparingCollectionNameEdit = false
            spacesetsDebugLog(
                "editCollectionName installed editor row=\(row) firstResponder=\(self.app.window?.firstResponder === field)",
                category: "Collections"
            )
        }
    }

    @objc func renameSelectedCollection(_ sender: Any?) {
        spacesetsDebugLog(
            "rename button action selectedRow=\(app.settingsUI.collections.tableView.selectedRow) selectedConfigIndex=\(selectedConfigurationIndex.map(String.init) ?? "<nil>")",
            category: "Collections"
        )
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
            spacesetsDebugLog("selectCollectionRow ignored invalid row=\(row)", category: "Collections")
            return
        }

        spacesetsDebugLog(
            "selectCollectionRow row=\(row) wasSelected=\(app.settingsUI.collections.tableView.selectedRow == row)",
            category: "Collections"
        )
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
        saveFieldsIntoSelectedConfiguration()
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
        saveFieldsIntoSelectedConfiguration()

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

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else {
            return
        }

        if field.identifier == AppCoordinator.collectionNameColumnID {
            if isPreparingCollectionNameEdit {
                spacesetsDebugLog("ignored collection name end-edit while preparing editor row=\(field.tag)", category: "Collections")
                return
            }

            editingCollectionNameRow = nil
            field.isEditable = false
            renameCollection(from: field)
            return
        }

        if app.settingsUI.collections.desktopFields.contains(where: { $0.value === field }) {
            saveFieldsIntoSelectedConfiguration()
            app.saveSettings()
            reloadCollectionTable()
        }
    }

    func refreshAll() {
        let profiler = SpaceSetsProfiler(
            "SettingsWindow.refreshAll",
            metadata: "uiReady=\(app.settingsUI.collections.tableView != nil && app.settingsUI.collections.monitorStack != nil) selectedTab=\(app.settingsWindowCoordinator.selectedSettingsTab()?.rawValue ?? "<none>")"
        )
        var profileResult = "result=unknown"
        defer {
            profiler.end(profileResult)
        }

        app.systemController.refreshStartAtLoginMenuItem()
        guard app.settingsUI.collections.tableView != nil,
              app.settingsUI.collections.monitorStack != nil else {
            profileResult = "result=no_ui"
            return
        }

        profiler.measure("refresh_common_controls") {
            app.shortcutSettingsController.refreshShortcutFields()
            app.switcherCoordinator.optionsController.refreshAutoHighlightControl()
            app.switcherCoordinator.optionsController.refreshCollectionBrowsingControl()
            app.switcherCoordinator.optionsController.refreshViewerSharedAppsControl()
            app.switcherCoordinator.optionsController.refreshReopenWithoutWindowsControl()
        }
        profiler.measure("refresh_collections_tab") {
            refreshCollectionsTabControls()
        }
        if app.settingsWindowCoordinator.isSelectedSettingsTab(.appSwitcher) {
            profiler.measure("refresh_app_switcher_tab") {
                app.switcherCoordinator.assignmentControlsController.refreshSwitcherBlocklistControls()
                app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
            }
        }
        profileResult = "result=ok selectedTab=\(app.settingsWindowCoordinator.selectedSettingsTab()?.rawValue ?? "<none>")"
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

        for subview in app.settingsUI.collections.monitorStack.arrangedSubviews {
            app.settingsUI.collections.monitorStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        app.settingsUI.collections.desktopFields.removeAll()

        guard let configuration = selectedConfiguration else {
            return
        }

        for (index, display) in app.displays.enumerated() {
            let row = horizontalRow()

            let label = monitorLabelView(for: display, index: index)

            let desktopField = NSTextField(string: String(configuration.assignments[display.id] ?? index + 1))
            desktopField.alignment = .right
            desktopField.target = app.collectionActionsController
            desktopField.action = #selector(CollectionActionsController.saveConfiguration(_:))
            desktopField.delegate = self
            desktopField.toolTip = "Desktop number to switch this display to when the selected collection is applied."
            desktopField.widthAnchor.constraint(equalToConstant: 64).isActive = true

            row.addArrangedSubview(label)
            row.addArrangedSubview(formLabel("Desktop"))
            row.addArrangedSubview(desktopField)

            app.settingsUI.collections.monitorStack.addArrangedSubview(row)
            app.settingsUI.collections.desktopFields[display.id] = desktopField
        }
    }

    func reloadDisplays(refreshSpaceCache: Bool = true) {
        app.spaceService.reloadDisplays()
        if refreshSpaceCache {
            app.refreshDesktopSpaceCache()
        }
    }

    func displayID(for screen: NSScreen, fallbackIndex: Int) -> String {
        SpaceService.displayID(for: screen, fallbackIndex: fallbackIndex)
    }

    var selectedConfigurationIndex: Int? {
        guard let selectedID = app.settings.selectedConfigurationID else {
            return nil
        }
        return app.settings.configurations.firstIndex(where: { $0.id == selectedID })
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
            spacesetsDebugLog("renameCollection invalid row=\(row)", category: "Collections")
            reloadCollectionTable()
            return
        }

        let requestedName = field.stringValue
        let trimmedName = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentName = app.settings.configurations[row].name
        spacesetsDebugLog("renameCollection row=\(row) current=\(currentName) new=\(trimmedName)", category: "Collections")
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
        app.setStatus("Renamed collection.")
    }

    func commitEditing() {
        app.window?.makeFirstResponder(nil)
    }

    func saveFieldsIntoSelectedConfiguration() {
        guard let index = selectedConfigurationIndex else {
            return
        }

        for (displayID, field) in app.settingsUI.collections.desktopFields {
            if let value = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) {
                try? app.settingsService.updateDesktopAssignment(
                    configurationIndex: index,
                    displayID: displayID,
                    desktopNumber: value
                )
            }
        }
    }

    func desktopSummary(for configuration: DesktopConfiguration) -> String {
        app.displays
            .compactMap { configuration.assignments[$0.id] }
            .map(String.init)
            .joined(separator: "+")
    }

    func fullDesktopSummary(for configuration: DesktopConfiguration) -> String {
        app.displays
            .map { display in
                let desktopNumber = configuration.assignments[display.id] ?? 1
                return "\(monitorLabel(for: display)) (\(display.name)): Desktop \(desktopNumber)"
            }
            .joined(separator: "\n")
    }

    func monitorLabel(for display: DisplayInfo) -> String {
        guard let index = app.displays.firstIndex(where: { $0.id == display.id }) else {
            return "M?"
        }
        return SpaceSets.monitorLabel(forDisplayAt: index)
    }

    func monitorLabelView(for display: DisplayInfo, index: Int) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.toolTip = display.name

        let badge = monitorNumberBadge(index + 1)
        container.addSubview(badge)

        let label = copyableLabel(SpaceSets.monitorLabel(forDisplayAt: index))
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.toolTip = display.name
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 92),
            container.heightAnchor.constraint(equalToConstant: 26),
            badge.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            badge.topAnchor.constraint(equalTo: container.topAnchor),
            label.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 7),
            label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor)
        ])

        return container
    }
}
