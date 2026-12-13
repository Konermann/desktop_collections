import AppKit
import Foundation

final class SwitcherAssignmentActionsController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func addSwitcherAssignedApps(_ entries: [SwitcherKnownApp]) {
        guard !entries.isEmpty else {
            app.setStatus("Highlight at least one app first.", isError: true)
            return
        }

        let collectionKeys = app.switcherCoordinator.assignmentRowsController.selectedSwitcherAssignmentCollectionKeys()
        guard !collectionKeys.isEmpty else {
            app.setStatus("Check at least one collection target first.", isError: true)
            return
        }

        let targetNames = collectionKeys
            .map(app.switcherCoordinator.assignmentRowsController.switcherAssignmentTargetName)
            .joined(separator: ", ")

        var addedCount = 0
        var duplicateCount = 0
        for entry in entries {
            for collectionKey in collectionKeys {
                do {
                    if try app.settingsService.addSwitcherApplication(
                        entry,
                        toCollectionKey: collectionKey,
                        globalCollectionKeys: AppCoordinator.switcherGlobalCollectionKeys
                    ) {
                        addedCount += 1
                    } else {
                        duplicateCount += 1
                    }
                } catch {
                    duplicateCount += 1
                }
            }
        }

        if addedCount > 0 {
            app.saveSettings()
        }
        clearSwitcherAssignmentSelectionState()
        app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
        if addedCount > 0 {
            app.switcherCoordinator.blocklistController.refreshVisibleSwitcherAfterSettingsChange()
        }

        if addedCount > 0 {
            app.setStatus("Added \(entries.count) highlighted app\(entries.count == 1 ? "" : "s") to \(targetNames).")
        } else if duplicateCount > 0 {
            app.setStatus("Highlighted app\(entries.count == 1 ? "" : "s") already assigned to the selected target\(collectionKeys.count == 1 ? "" : "s").")
        } else {
            app.setStatus("Nothing changed.")
        }
    }

    @objc func addHighlightedSwitcherAssignmentApps(_ sender: Any?) {
        addSwitcherAssignedApps(app.switcherCoordinator.assignmentRowsController.highlightedSwitcherAssignmentEntries())
    }

    @objc func clearHighlightedSwitcherAssignmentApps(_ sender: Any?) {
        guard !app.switcherCoordinator.highlightedAssignmentAppIDs.isEmpty else {
            return
        }

        app.switcherCoordinator.highlightedAssignmentAppIDs.removeAll()
        app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
        app.setStatus("Cleared app highlights.")
    }

    func clearSwitcherAssignmentSelectionState() {
        app.switcherCoordinator.highlightedAssignmentAppIDs.removeAll()
        for switchControl in app.switcherCoordinator.assignmentControlsController.switcherAssignmentCollectionSwitches() {
            switchControl.state = .off
        }
    }

    func toggleHighlightedSwitcherAssignmentApp(_ entry: SwitcherKnownApp) {
        if app.switcherCoordinator.highlightedAssignmentAppIDs.contains(entry.id) {
            app.switcherCoordinator.highlightedAssignmentAppIDs.remove(entry.id)
            app.setStatus("Unhighlighted \(entry.name).")
        } else {
            app.switcherCoordinator.highlightedAssignmentAppIDs.insert(entry.id)
            app.setStatus("Highlighted \(entry.name).")
        }
        app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
    }

    func toggleWindowPerCollectionApp(_ entry: SwitcherKnownApp) {
        app.settingsWindowCoordinator.layoutController.preserveSelectedSettingsTabScrollPosition()
        let enabled = !app.settingsService.isSwitcherApplicationWindowPerCollection(entry.id)
        app.settingsService.setSwitcherApplicationWindowPerCollection(entry, enabled: enabled)
        app.saveSettings()
        app.invalidateSwitcherPlacementStatusCache()
        app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
        app.settingsWindowCoordinator.layoutController.restorePendingSettingsTabScrollPositionIfNeeded()
        app.switcherCoordinator.blocklistController.refreshVisibleSwitcherAfterSettingsChange()
        app.setStatus(enabled ?
            "\(entry.name) now uses one window per collection." :
            "\(entry.name) now uses normal app activation.")
    }

    func toggleAllDesktopsApp(_ entry: SwitcherKnownApp) {
        app.settingsWindowCoordinator.layoutController.preserveSelectedSettingsTabScrollPosition()
        let enabled = !app.settingsService.isSwitcherApplicationAssignedToAllDesktops(entry.id)
        app.settingsService.setSwitcherApplicationAssignedToAllDesktops(entry, enabled: enabled)
        app.saveSettings()
        app.invalidateSwitcherPlacementStatusCache()
        app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
        app.settingsWindowCoordinator.layoutController.restorePendingSettingsTabScrollPositionIfNeeded()
        app.switcherCoordinator.blocklistController.refreshVisibleSwitcherAfterSettingsChange()
        app.setStatus(enabled ?
            "\(entry.name) is now treated as assigned to All Desktops." :
            "\(entry.name) now follows its detected collection windows.")
    }

    func renameSwitcherApplication(_ entry: SwitcherKnownApp) {
        guard let window = app.window else {
            return
        }

        let identityLookup = app.switcherCoordinator.appIdentityLookupController
        let currentDisplayName = identityLookup.customSwitcherAppName(for: entry.id) ?? entry.name
        let alert = NSAlert()
        alert.messageText = "Rename \(currentDisplayName)"
        alert.informativeText = "Set the name shown by Desktop Collections. Leave it empty to restore the app's original name."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let nameField = NSTextField(string: currentDisplayName)
        nameField.frame = NSRect(x: 0, y: 0, width: 320, height: 24)
        nameField.placeholderString = entry.name
        alert.accessoryView = nameField
        alert.window.initialFirstResponder = nameField

        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn,
                  let self else {
                return
            }

            let requestedName = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let customName = requestedName.isEmpty || requestedName == entry.name ? nil : requestedName
            self.app.settingsWindowCoordinator.layoutController.preserveSelectedSettingsTabScrollPosition()
            self.app.settingsService.setSwitcherAppDisplayName(customName, for: entry.id)
            self.app.saveSettings()
            self.app.invalidateSwitcherPlacementStatusCache()
            self.app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
            self.app.switcherCoordinator.assignmentControlsController.refreshSwitcherBlocklistControls()
            self.app.settingsWindowCoordinator.layoutController.restorePendingSettingsTabScrollPositionIfNeeded()
            self.app.switcherCoordinator.blocklistController.refreshVisibleSwitcherAfterSettingsChange()

            if let customName {
                self.app.setStatus("Renamed \(entry.name) to \(customName) in Desktop Collections.")
            } else {
                self.app.setStatus("Restored the original name \(entry.name).")
            }
        }
    }

    @objc func addSelectedSwitcherBlockedApp(_ sender: Any?) {
        guard let entry = app.settingsUI.appSwitcher.blocklistPopup.selectedItem?.representedObject as? SwitcherBlockedApp else {
            app.setStatus("No switcher app is available to hide.", isError: true)
            return
        }

        var blocklist = app.switcherCoordinator.appIdentityLookupController.currentSwitcherBlocklist
        guard !blocklist.contains(where: { $0.id == entry.id }) else {
            app.switcherCoordinator.assignmentControlsController.refreshSwitcherBlocklistControls()
            app.setStatus("\(entry.name) is already hidden from the switcher.")
            return
        }

        blocklist.append(entry)
        app.settingsService.setSwitcherBlocklist(blocklist)
        app.saveSettings()
        app.switcherCoordinator.assignmentControlsController.refreshSwitcherBlocklistControls()
        app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
        app.switcherCoordinator.blocklistController.refreshVisibleSwitcherAfterSettingsChange(
            closeWhenSelectionIsEmpty: true
        )
        app.setStatus("Hidden \(entry.name) from the switcher.")
    }

    @objc func removeSwitcherBlockedApp(_ sender: Any?) {
        guard let button = sender as? NSButton,
              let id = button.identifier?.rawValue else {
            return
        }

        let blocklist = app.switcherCoordinator.appIdentityLookupController.currentSwitcherBlocklist
        guard let removedEntry = blocklist.first(where: { $0.id == id }) else {
            app.switcherCoordinator.assignmentControlsController.refreshSwitcherBlocklistControls()
            return
        }

        app.settingsService.setSwitcherBlocklist(blocklist.filter { $0.id != id })
        app.saveSettings()
        app.switcherCoordinator.assignmentControlsController.refreshSwitcherBlocklistControls()
        app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
        app.switcherCoordinator.blocklistController.refreshVisibleSwitcherAfterSettingsChange(
            closeWhenSelectionIsEmpty: true
        )
        app.setStatus("\(removedEntry.name) can appear in the switcher again.")
    }

    @objc func removeSwitcherAssignedApp(_ sender: Any?) {
        guard let button = sender as? NSButton,
              let rawValue = button.identifier?.rawValue else {
            return
        }

        let parts = rawValue.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2,
              !parts[0].isEmpty else {
            app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
            return
        }

        removeSwitcherAssignedApp(collectionKey: String(parts[0]), appID: String(parts[1]))
    }

    func removeSwitcherAssignedApp(collectionKey: String, appID: String) {
        app.settingsWindowCoordinator.layoutController.preserveSelectedSettingsTabScrollPosition()
        let removedEntry: SwitcherKnownApp?
        do {
            removedEntry = try app.settingsService.removeSwitcherApplication(
                id: appID,
                fromCollectionKey: collectionKey,
                globalCollectionKeys: AppCoordinator.switcherGlobalCollectionKeys
            )
        } catch {
            removedEntry = nil
        }
        guard let removedEntry else {
            app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
            app.settingsWindowCoordinator.layoutController.restorePendingSettingsTabScrollPositionIfNeeded()
            return
        }

        app.saveSettings()
        app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
        app.settingsWindowCoordinator.layoutController.restorePendingSettingsTabScrollPositionIfNeeded()
        app.switcherCoordinator.blocklistController.refreshVisibleSwitcherAfterSettingsChange()
        app.setStatus(
            "Removed \(removedEntry.name) from \(app.switcherCoordinator.assignmentRowsController.switcherAssignmentTargetName(for: collectionKey))."
        )
    }

    func confirmForgetSwitcherApplication(_ entry: SwitcherKnownApp) {
        guard let window = app.window else {
            return
        }

        let displayName = app.switcherCoordinator.appIdentityLookupController.switcherDisplayName(for: entry)
        let alert = NSAlert()
        alert.messageText = "Forget \(displayName) from Desktop Collections?"
        alert.informativeText = "This removes the app from every collection, Quick Access, Search Only, Window per Collection, All Desktops, Hidden Apps, custom names, browser overrides, and its per-app usage statistics. It does not quit or uninstall the app."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Forget App")
        alert.addButton(withTitle: "Cancel")

        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn,
                  let self else {
                return
            }
            self.forgetSwitcherApplication(entry, displayName: displayName)
        }
    }

    private func forgetSwitcherApplication(_ entry: SwitcherKnownApp, displayName: String) {
        app.settingsWindowCoordinator.layoutController.preserveSelectedSettingsTabScrollPosition()
        let result = app.settingsService.forgetSwitcherApplication(id: entry.id)
        let removedStatistics = app.switcherCoordinator.usageController.removeStatistics(forAppIDs: [entry.id])
        app.switcherCoordinator.highlightedAssignmentAppIDs.remove(entry.id)
        app.switcherCoordinator.appUsageOrder.removeValue(forKey: entry.id)
        app.saveSettings()
        app.invalidateSwitcherPlacementStatusCache()
        app.switcherCoordinator.assignmentControlsController.refreshAppSwitcherControls()
        app.settingsWindowCoordinator.layoutController.restorePendingSettingsTabScrollPositionIfNeeded()
        app.switcherCoordinator.blocklistController.refreshVisibleSwitcherAfterSettingsChange(
            closeWhenSelectionIsEmpty: true
        )
        app.linkRoutingSettingsController.refreshControls()
        app.usageStatisticsController.refreshControls()

        let removedCount = result.removedReferenceCount + removedStatistics
        app.setStatus("Forgot \(displayName) from Desktop Collections (\(removedCount) saved reference\(removedCount == 1 ? "" : "s") removed).")
    }

}
