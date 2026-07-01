import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppCoordinator {
func switcherBlocklistCandidateEntries() -> [(SwitcherBlockedApp, NSRunningApplication)] {
    let blockedIDs = Set(currentSwitcherBlocklist.map(\.id))
    let allRecords = switcherRunningAppRecords(includeBlocked: true)
    let records = allRecords
        .filter { !switcherRecord($0, isAssignedBy: blockedIDs, runningRecords: allRecords) }
        .sorted { sortSwitcherApplications($0.application, $1.application) }
    logSwitcherDuplicateAppRecords(records, context: "blocklist candidates")
    return records.map { record in
        return (
            SwitcherBlockedApp(id: record.id, name: switcherAppName(for: record)),
            record.application
        )
    }
}

func rebuildSwitcherBlocklistRows() {
    guard settingsUI.appSwitcher.blocklistStack != nil else {
        return
    }

    for subview in settingsUI.appSwitcher.blocklistStack.arrangedSubviews {
        settingsUI.appSwitcher.blocklistStack.removeArrangedSubview(subview)
        subview.removeFromSuperview()
    }

    let entries = currentSwitcherBlocklist
    guard !entries.isEmpty else {
        let emptyLabel = copyableLabel("No hidden apps.")
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 12)
        settingsUI.appSwitcher.blocklistStack.addArrangedSubview(emptyLabel)
        return
    }

    for entry in entries {
        let row = horizontalRow()

        let label = copyableLabel(entry.name)
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = entry.id
        label.widthAnchor.constraint(equalToConstant: 250).isActive = true

        let removeButton = NSButton(title: "Show", target: self, action: #selector(removeSwitcherBlockedApp(_:)))
        removeButton.bezelStyle = .rounded
        removeButton.identifier = NSUserInterfaceItemIdentifier(entry.id)
        removeButton.toolTip = "Remove \(entry.name) from the switcher blocklist."

        row.addArrangedSubview(label)
        row.addArrangedSubview(removeButton)
        settingsUI.appSwitcher.blocklistStack.addArrangedSubview(row)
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

    let previousSelectedRowID = selectedSwitcherRow()?.configuration.id
    switcherRows = availableSwitcherCollectionRows()
    guard switcherRows.contains(where: { !$0.items.isEmpty }) else {
        hideWindowSwitcher()
        return
    }

    if let previousSelectedRowID,
       let rowIndex = switcherRows.firstIndex(where: { $0.configuration.id == previousSelectedRowID }) {
        selectedSwitcherCollectionIndex = rowIndex
    } else {
        selectedSwitcherCollectionIndex = min(selectedSwitcherCollectionIndex, switcherRows.count - 1)
    }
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

    let previousSelectedRowID = selectedSwitcherRow()?.configuration.id
    switcherRows = availableSwitcherCollectionRows()
    guard switcherRows.contains(where: { !$0.items.isEmpty }) else {
        hideWindowSwitcher()
        return
    }

    if let previousSelectedRowID,
       let rowIndex = switcherRows.firstIndex(where: { $0.configuration.id == previousSelectedRowID }) {
        selectedSwitcherCollectionIndex = rowIndex
    } else {
        selectedSwitcherCollectionIndex = min(selectedSwitcherCollectionIndex, switcherRows.count - 1)
    }
    refreshSelectedSwitcherItems()
    renderSwitcherItems()
    showSwitcherPanel()
}
}
