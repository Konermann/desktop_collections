import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
@objc func refreshSwitcherBlocklistOptions(_ sender: Any?) {
    refreshSwitcherBlocklistControls()
    setStatus("Switcher app list refreshed.")
}

@objc func refreshSwitcherAssignmentOptions(_ sender: Any?) {
    refreshSwitcherAssignmentControls()
    setStatus("Switcher assignment app list refreshed.")
}

@objc func addSelectedSwitcherAssignedApp(_ sender: Any?) {
    guard let entry = switcherAssignmentAppPopup.selectedItem?.representedObject as? SwitcherKnownApp else {
        setStatus("No running app is available to add.", isError: true)
        return
    }

    let collectionIndexes = selectedSwitcherAssignmentCollectionIndexes()
    guard !collectionIndexes.isEmpty else {
        setStatus("Check at least one collection first.", isError: true)
        return
    }

    var addedNames: [String] = []
    var duplicateNames: [String] = []
    for collectionIndex in collectionIndexes {
        if addSwitcherApplication(entry, toCollectionAt: collectionIndex) {
            addedNames.append(settings.configurations[collectionIndex].name)
        } else {
            duplicateNames.append(settings.configurations[collectionIndex].name)
        }
    }

    store.save(settings)
    refreshSwitcherAssignmentControls()
    refreshVisibleSwitcherAfterAssignmentChange()

    if addedNames.isEmpty {
        setStatus("\(entry.name) is already assigned to \(duplicateNames.joined(separator: ", ")).")
    } else {
        setStatus("Added \(entry.name) to \(addedNames.joined(separator: ", ")).")
    }
}

@objc func addSelectedSwitcherBlockedApp(_ sender: Any?) {
    guard let entry = switcherBlocklistPopup.selectedItem?.representedObject as? SwitcherBlockedApp else {
        setStatus("No switcher app is available to hide.", isError: true)
        return
    }

    var blocklist = currentSwitcherBlocklist
    guard !blocklist.contains(where: { $0.id == entry.id }) else {
        refreshSwitcherBlocklistControls()
        setStatus("\(entry.name) is already hidden from the switcher.")
        return
    }

    blocklist.append(entry)
    settings.switcherBlocklist = sortedSwitcherBlocklist(blocklist)
    store.save(settings)
    refreshSwitcherBlocklistControls()
    refreshSwitcherAssignmentControls()
    refreshVisibleSwitcherAfterBlocklistChange()
    setStatus("Hidden \(entry.name) from the switcher.")
}

@objc func removeSwitcherBlockedApp(_ sender: Any?) {
    guard let button = sender as? NSButton,
          let id = button.identifier?.rawValue else {
        return
    }

    let blocklist = currentSwitcherBlocklist
    guard let removedEntry = blocklist.first(where: { $0.id == id }) else {
        refreshSwitcherBlocklistControls()
        return
    }

    settings.switcherBlocklist = blocklist.filter { $0.id != id }
    store.save(settings)
    refreshSwitcherBlocklistControls()
    refreshSwitcherAssignmentControls()
    refreshVisibleSwitcherAfterBlocklistChange()
    setStatus("\(removedEntry.name) can appear in the switcher again.")
}

@objc func removeSwitcherAssignedApp(_ sender: Any?) {
    guard let button = sender as? NSButton,
          let rawValue = button.identifier?.rawValue else {
        return
    }

    let parts = rawValue.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2,
          let collectionIndex = Int(parts[0]),
          settings.configurations.indices.contains(collectionIndex) else {
        refreshSwitcherAssignmentControls()
        return
    }

    let appID = String(parts[1])
    guard let removedEntry = removeSwitcherApplication(id: appID, fromCollectionAt: collectionIndex) else {
        refreshSwitcherAssignmentControls()
        return
    }

    store.save(settings)
    refreshSwitcherAssignmentControls()
    refreshVisibleSwitcherAfterAssignmentChange()
    setStatus("Removed \(removedEntry.name) from \(settings.configurations[collectionIndex].name).")
}

@objc func restartSpaceSets(_ sender: Any?) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = ["-n", Bundle.main.bundleURL.path]

    do {
        try process.run()
        NSApp.terminate(nil)
    } catch {
        setStatus("Could not restart SpaceSets: \(error.localizedDescription)", isError: true)
    }
}

func refreshSwitcherBlocklistControls() {
    guard switcherBlocklistPopup != nil,
          switcherBlocklistAddButton != nil,
          switcherBlocklistStack != nil else {
        return
    }

    switcherBlocklistPopup.removeAllItems()
    let candidates = switcherBlocklistCandidateEntries()
    if candidates.isEmpty {
        switcherBlocklistPopup.addItem(withTitle: "No visible apps to hide")
        switcherBlocklistPopup.isEnabled = false
        switcherBlocklistAddButton.isEnabled = false
    } else {
        for (entry, application) in candidates {
            switcherBlocklistPopup.addItem(withTitle: entry.name)
            let item = switcherBlocklistPopup.lastItem
            item?.representedObject = entry
            item?.image = application.icon
        }
        switcherBlocklistPopup.isEnabled = true
        switcherBlocklistAddButton.isEnabled = true
    }

    rebuildSwitcherBlocklistRows()
}

func refreshSwitcherAssignmentControls() {
    guard switcherAssignmentAppPopup != nil,
          switcherAssignmentCollectionStack != nil,
          switcherAssignmentToggleAllButton != nil,
          switcherAssignmentAddButton != nil,
          switcherAssignmentStack != nil else {
        return
    }

    let checkedCollectionIDs = selectedSwitcherAssignmentCollectionIDs()
    switcherAssignmentAppPopup.removeAllItems()
    let candidates = switcherAssignmentCandidateEntries()
    if candidates.isEmpty {
        switcherAssignmentAppPopup.addItem(withTitle: "No running apps")
        switcherAssignmentAppPopup.isEnabled = false
    } else {
        for (entry, application) in candidates {
            switcherAssignmentAppPopup.addItem(withTitle: entry.name)
            let item = switcherAssignmentAppPopup.lastItem
            item?.representedObject = entry
            item?.image = application.icon
        }
        switcherAssignmentAppPopup.isEnabled = true
    }

    rebuildSwitcherAssignmentCollectionCheckboxes(checkedCollectionIDs: checkedCollectionIDs)
    switcherAssignmentAddButton.isEnabled = switcherAssignmentAppPopup.isEnabled &&
        !settings.configurations.isEmpty
    switcherAssignmentToggleAllButton.isEnabled = !settings.configurations.isEmpty

    rebuildSwitcherAssignmentRows()
}

@objc func toggleAllSwitcherAssignmentCollections(_ sender: Any?) {
    let checkboxes = switcherAssignmentCollectionCheckboxes()
    guard !checkboxes.isEmpty else {
        return
    }

    let shouldEnableAll = checkboxes.contains { $0.state != .on }
    for checkbox in checkboxes {
        checkbox.state = shouldEnableAll ? .on : .off
    }
}

func rebuildSwitcherAssignmentCollectionCheckboxes(checkedCollectionIDs: Set<String>) {
    for subview in switcherAssignmentCollectionStack.arrangedSubviews {
        switcherAssignmentCollectionStack.removeArrangedSubview(subview)
        subview.removeFromSuperview()
    }

    let fallbackSelectedID = settings.selectedConfigurationID ?? settings.configurations.first?.id
    for configuration in settings.configurations {
        let checkbox = NSButton(checkboxWithTitle: configuration.name, target: nil, action: nil)
        checkbox.identifier = NSUserInterfaceItemIdentifier(configuration.id.uuidString)
        checkbox.toolTip = "Assign the selected app to \(configuration.name)."
        if checkedCollectionIDs.contains(configuration.id.uuidString) ||
            (checkedCollectionIDs.isEmpty && configuration.id == fallbackSelectedID) {
            checkbox.state = .on
        }
        switcherAssignmentCollectionStack.addArrangedSubview(checkbox)
    }
}

func switcherAssignmentCollectionCheckboxes() -> [NSButton] {
    guard switcherAssignmentCollectionStack != nil else {
        return []
    }
    return switcherAssignmentCollectionStack.arrangedSubviews.compactMap { $0 as? NSButton }
}

func selectedSwitcherAssignmentCollectionIDs() -> Set<String> {
    Set(switcherAssignmentCollectionCheckboxes().compactMap { checkbox in
        checkbox.state == .on ? checkbox.identifier?.rawValue : nil
    })
}

func selectedSwitcherAssignmentCollectionIndexes() -> [Int] {
    let selectedIDs = selectedSwitcherAssignmentCollectionIDs()
    return settings.configurations.indices.filter { index in
        selectedIDs.contains(settings.configurations[index].id.uuidString)
    }
}

func switcherAssignmentCandidateEntries() -> [(SwitcherKnownApp, NSRunningApplication)] {
    var seenIDs = Set<String>()
    return runningSwitcherApplications()
        .sorted(by: sortSwitcherApplications)
        .compactMap { application in
            guard let id = switcherAppIdentifier(for: application),
                  seenIDs.insert(id).inserted else {
                return nil
            }

            return (
                SwitcherKnownApp(id: id, name: switcherAppName(for: application)),
                application
            )
        }
}

func rebuildSwitcherAssignmentRows() {
    guard switcherAssignmentStack != nil else {
        return
    }

    for subview in switcherAssignmentStack.arrangedSubviews {
        switcherAssignmentStack.removeArrangedSubview(subview)
        subview.removeFromSuperview()
    }

    let collectionApps = settings.switcherCollectionApps ?? [:]
    var didAddRow = false

    for (collectionIndex, configuration) in settings.configurations.enumerated() {
        let entries = (collectionApps[configuration.id.uuidString] ?? []).sorted(by: sortSwitcherKnownApps)
        guard !entries.isEmpty else {
            continue
        }

        let collectionLabel = NSTextField(labelWithString: configuration.name)
        collectionLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        collectionLabel.textColor = .secondaryLabelColor
        switcherAssignmentStack.addArrangedSubview(collectionLabel)
        didAddRow = true

        for entry in entries {
            let row = horizontalRow()

            let label = NSTextField(labelWithString: entry.name)
            label.lineBreakMode = .byTruncatingTail
            label.toolTip = entry.id
            label.widthAnchor.constraint(equalToConstant: 250).isActive = true

            let removeButton = NSButton(title: "Remove", target: self, action: #selector(removeSwitcherAssignedApp(_:)))
            removeButton.bezelStyle = .rounded
            removeButton.identifier = NSUserInterfaceItemIdentifier("\(collectionIndex)\t\(entry.id)")
            removeButton.toolTip = "Remove \(entry.name) from this switcher collection."

            row.addArrangedSubview(label)
            row.addArrangedSubview(removeButton)
            switcherAssignmentStack.addArrangedSubview(row)
        }
    }

    if !didAddRow {
        let emptyLabel = NSTextField(labelWithString: "No apps assigned. Unknown running apps appear in Collection 1.")
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 12)
        switcherAssignmentStack.addArrangedSubview(emptyLabel)
    }
}

func switcherBlocklistCandidateEntries() -> [(SwitcherBlockedApp, NSRunningApplication)] {
    var seenIDs = Set<String>()
    return switcherBlocklistCandidateApplications().compactMap { application in
        guard let id = switcherAppIdentifier(for: application),
              seenIDs.insert(id).inserted else {
            return nil
        }

        return (
            SwitcherBlockedApp(id: id, name: switcherAppName(for: application)),
            application
        )
    }
}

func rebuildSwitcherBlocklistRows() {
    guard switcherBlocklistStack != nil else {
        return
    }

    for subview in switcherBlocklistStack.arrangedSubviews {
        switcherBlocklistStack.removeArrangedSubview(subview)
        subview.removeFromSuperview()
    }

    let entries = currentSwitcherBlocklist
    guard !entries.isEmpty else {
        let emptyLabel = NSTextField(labelWithString: "No hidden apps.")
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 12)
        switcherBlocklistStack.addArrangedSubview(emptyLabel)
        return
    }

    for entry in entries {
        let row = horizontalRow()

        let label = NSTextField(labelWithString: entry.name)
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = entry.id
        label.widthAnchor.constraint(equalToConstant: 250).isActive = true

        let removeButton = NSButton(title: "Show", target: self, action: #selector(removeSwitcherBlockedApp(_:)))
        removeButton.bezelStyle = .rounded
        removeButton.identifier = NSUserInterfaceItemIdentifier(entry.id)
        removeButton.toolTip = "Remove \(entry.name) from the switcher blocklist."

        row.addArrangedSubview(label)
        row.addArrangedSubview(removeButton)
        switcherBlocklistStack.addArrangedSubview(row)
    }
}

func sortedSwitcherBlocklist(_ blocklist: [SwitcherBlockedApp]) -> [SwitcherBlockedApp] {
    blocklist.sorted {
        $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
    }
}

func refreshVisibleSwitcherAfterBlocklistChange() {
    guard switcherPanel?.isVisible == true else {
        return
    }

    switcherRows = availableSwitcherCollectionRows()
    guard switcherRows.contains(where: { !$0.applications.isEmpty }) else {
        hideWindowSwitcher()
        return
    }

    selectedSwitcherCollectionIndex = min(selectedSwitcherCollectionIndex, switcherRows.count - 1)
    refreshSelectedSwitcherItems()
    guard !switcherItems.isEmpty else {
        hideWindowSwitcher()
        return
    }

    selectedSwitcherIndex = min(selectedSwitcherIndex, switcherItems.count - 1)
    renderSwitcherItems()
    showSwitcherPanel()
}

func refreshVisibleSwitcherAfterAssignmentChange() {
    guard switcherPanel?.isVisible == true else {
        return
    }

    switcherRows = availableSwitcherCollectionRows()
    guard switcherRows.contains(where: { !$0.applications.isEmpty }) else {
        hideWindowSwitcher()
        return
    }

    selectedSwitcherCollectionIndex = min(selectedSwitcherCollectionIndex, switcherRows.count - 1)
    refreshSelectedSwitcherItems()
    renderSwitcherItems()
    showSwitcherPanel()
}

}
