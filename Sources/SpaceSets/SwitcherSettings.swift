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
        setStatus("No unassigned app is available to add.", isError: true)
        return
    }

    guard let collectionID = switcherAssignmentCollectionPopup.selectedItem?.representedObject as? String,
          let collectionIndex = settings.configurations.firstIndex(where: { $0.id.uuidString == collectionID }) else {
        setStatus("Choose a collection first.", isError: true)
        return
    }

    guard addSwitcherApplication(entry, toCollectionAt: collectionIndex) else {
        setStatus("\(entry.name) is already assigned to \(settings.configurations[collectionIndex].name).")
        refreshSwitcherAssignmentControls()
        return
    }

    store.save(settings)
    refreshSwitcherAssignmentControls()
    refreshVisibleSwitcherAfterAssignmentChange()
    setStatus("Added \(entry.name) to \(settings.configurations[collectionIndex].name).")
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
          switcherAssignmentCollectionPopup != nil,
          switcherAssignmentAddButton != nil,
          switcherAssignmentStack != nil else {
        return
    }

    switcherAssignmentAppPopup.removeAllItems()
    let candidates = switcherAssignmentCandidateEntries()
    if candidates.isEmpty {
        switcherAssignmentAppPopup.addItem(withTitle: "No unassigned running apps")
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

    switcherAssignmentCollectionPopup.removeAllItems()
    for (index, configuration) in settings.configurations.enumerated() {
        switcherAssignmentCollectionPopup.addItem(withTitle: configuration.name)
        let item = switcherAssignmentCollectionPopup.lastItem
        item?.representedObject = configuration.id.uuidString
        if configuration.id == settings.selectedConfigurationID {
            switcherAssignmentCollectionPopup.selectItem(at: index)
        }
    }
    switcherAssignmentCollectionPopup.isEnabled = !settings.configurations.isEmpty
    switcherAssignmentAddButton.isEnabled = switcherAssignmentAppPopup.isEnabled &&
        switcherAssignmentCollectionPopup.isEnabled

    rebuildSwitcherAssignmentRows()
}

func switcherAssignmentCandidateEntries() -> [(SwitcherKnownApp, NSRunningApplication)] {
    let assignedIDs = currentSwitcherAssignedApplicationIDs()
    var seenIDs = Set<String>()
    return runningSwitcherApplications()
        .sorted(by: sortSwitcherApplications)
        .compactMap { application in
            guard let id = switcherAppIdentifier(for: application),
                  !assignedIDs.contains(id),
                  seenIDs.insert(id).inserted else {
                return nil
            }

            return (
                SwitcherKnownApp(id: id, name: switcherAppName(for: application)),
                application
            )
        }
}

func currentSwitcherAssignedApplicationIDs() -> Set<String> {
    let validCollectionIDs = Set(settings.configurations.map { $0.id.uuidString })
    return Set((settings.switcherCollectionApps ?? [:]).flatMap { item in
        validCollectionIDs.contains(item.key) ? item.value.map(\.id) : []
    })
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
        let emptyLabel = NSTextField(labelWithString: "No apps assigned. Unassigned apps appear under Non-Collection.")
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
