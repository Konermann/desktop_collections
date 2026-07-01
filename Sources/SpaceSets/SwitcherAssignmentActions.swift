import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
func addSwitcherAssignedApps(_ entries: [SwitcherKnownApp]) {
    spacesetsDebugLog(
        "add highlighted requested count=\(entries.count) selectedTargets=\(selectedSwitcherAssignmentCollectionKeys().joined(separator: ","))",
        category: "SwitcherAssign"
    )
    guard !entries.isEmpty else {
        setStatus("Highlight at least one app first.", isError: true)
        return
    }

    var collectionKeys = selectedSwitcherAssignmentCollectionKeys()
    guard !collectionKeys.isEmpty else {
        setStatus("Check at least one collection target first.", isError: true)
        return
    }

    if collectionKeys.contains(Self.switcherEveryCollectionKey) {
        collectionKeys = [Self.switcherEveryCollectionKey]
    }
    let targetNames = collectionKeys.map(switcherAssignmentTargetName).joined(separator: ", ")

    var addedCount = 0
    var duplicateCount = 0
    var skippedSharedNames: [String] = []
    for entry in entries {
        if collectionKeys != [Self.switcherEveryCollectionKey],
           isSwitcherApplicationAssignedToEveryCollection(entry.id) {
            skippedSharedNames.append(entry.name)
            continue
        }

        for collectionKey in collectionKeys {
            if addSwitcherApplication(entry, toCollectionKey: collectionKey) {
                addedCount += 1
            } else {
                duplicateCount += 1
            }
        }
    }

    if addedCount > 0 {
        saveSettings()
    }
    clearSwitcherAssignmentSelectionState()
    refreshSwitcherAssignmentControls()
    if addedCount > 0 {
        refreshVisibleSwitcherAfterAssignmentChange()
    }

    if addedCount > 0 {
        setStatus("Added \(entries.count) highlighted app\(entries.count == 1 ? "" : "s") to \(targetNames).")
    } else if !skippedSharedNames.isEmpty {
        setStatus("\(skippedSharedNames.joined(separator: ", ")) already \(skippedSharedNames.count == 1 ? "is" : "are") assigned to Every Collection.", isError: true)
    } else if duplicateCount > 0 {
        setStatus("Highlighted app\(entries.count == 1 ? "" : "s") already assigned to the selected target\(collectionKeys.count == 1 ? "" : "s").")
    } else {
        setStatus("Nothing changed.")
    }
}

@objc func addHighlightedSwitcherAssignmentApps(_ sender: Any?) {
    addSwitcherAssignedApps(highlightedSwitcherAssignmentEntries())
}

@objc func clearHighlightedSwitcherAssignmentApps(_ sender: Any?) {
    guard !highlightedSwitcherAssignmentAppIDs.isEmpty else {
        return
    }

    highlightedSwitcherAssignmentAppIDs.removeAll()
    refreshSwitcherAssignmentControls()
    setStatus("Cleared app highlights.")
}

func clearSwitcherAssignmentSelectionState() {
    highlightedSwitcherAssignmentAppIDs.removeAll()
    for switchControl in switcherAssignmentCollectionSwitches() {
        switchControl.state = .off
    }
}

func toggleHighlightedSwitcherAssignmentApp(_ entry: SwitcherKnownApp) {
    spacesetsDebugLog(
        "toggle highlight requested id=\(entry.id) name=\(entry.name) wasHighlighted=\(highlightedSwitcherAssignmentAppIDs.contains(entry.id))",
        category: "SwitcherAssign"
    )
    if highlightedSwitcherAssignmentAppIDs.contains(entry.id) {
        highlightedSwitcherAssignmentAppIDs.remove(entry.id)
        setStatus("Unhighlighted \(entry.name).")
    } else {
        highlightedSwitcherAssignmentAppIDs.insert(entry.id)
        setStatus("Highlighted \(entry.name).")
    }
    refreshSwitcherAssignmentControls()
}

@objc func addSelectedSwitcherBlockedApp(_ sender: Any?) {
    guard let entry = settingsUI.appSwitcher.blocklistPopup.selectedItem?.representedObject as? SwitcherBlockedApp else {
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
    settingsService.setSwitcherBlocklist(blocklist)
    saveSettings()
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

    settingsService.setSwitcherBlocklist(blocklist.filter { $0.id != id })
    saveSettings()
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
          !parts[0].isEmpty else {
        refreshSwitcherAssignmentControls()
        return
    }

    removeSwitcherAssignedApp(collectionKey: String(parts[0]), appID: String(parts[1]))
}

func removeSwitcherAssignedApp(collectionKey: String, appID: String) {
    preserveSelectedSettingsTabScrollPosition()
    guard let removedEntry = removeSwitcherApplication(id: appID, fromCollectionKey: collectionKey) else {
        refreshSwitcherAssignmentControls()
        restorePendingSettingsTabScrollPositionIfNeeded()
        return
    }

    saveSettings()
    refreshSwitcherAssignmentControls()
    restorePendingSettingsTabScrollPositionIfNeeded()
    refreshVisibleSwitcherAfterAssignmentChange()
    setStatus("Removed \(removedEntry.name) from \(switcherAssignmentTargetName(for: collectionKey)).")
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
}
