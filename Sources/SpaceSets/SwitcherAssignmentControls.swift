import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppCoordinator {
func refreshSwitcherBlocklistControls() {
    let profiler = SpaceSetsProfiler("SettingsWindow.refreshSwitcherBlocklist")
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    guard settingsUI.appSwitcher.blocklistPopup != nil,
          settingsUI.appSwitcher.blocklistAddButton != nil,
          settingsUI.appSwitcher.blocklistStack != nil else {
        profileResult = "result=no_controls"
        return
    }

    settingsUI.appSwitcher.blocklistPopup.removeAllItems()
    let candidates = profiler.measure("candidate_entries") {
        switcherBlocklistCandidateEntries()
    }
    if candidates.isEmpty {
        settingsUI.appSwitcher.blocklistPopup.addItem(withTitle: "No visible apps to hide")
        settingsUI.appSwitcher.blocklistPopup.isEnabled = false
        settingsUI.appSwitcher.blocklistAddButton.isEnabled = false
    } else {
        profiler.measure("populate_popup", metadata: "candidates=\(candidates.count)") {
            for (entry, application) in candidates {
                settingsUI.appSwitcher.blocklistPopup.addItem(withTitle: entry.name)
                let item = settingsUI.appSwitcher.blocklistPopup.lastItem
                item?.representedObject = entry
                item?.image = switcherIcon(for: application)
            }
        }
        settingsUI.appSwitcher.blocklistPopup.isEnabled = true
        settingsUI.appSwitcher.blocklistAddButton.isEnabled = true
    }

    profiler.measure("rebuild_rows") {
        rebuildSwitcherBlocklistRows()
    }
    profileResult = "result=ok candidates=\(candidates.count)"
}

func refreshSwitcherAssignmentControls() {
    let profiler = SpaceSetsProfiler("SettingsWindow.refreshSwitcherAssignment")
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    guard settingsUI.appSwitcher.assignmentCandidateGrid != nil,
          settingsUI.appSwitcher.assignmentCollectionStack != nil,
          settingsUI.appSwitcher.assignmentToggleAllButton != nil,
          settingsUI.appSwitcher.assignmentAddHighlightedButton != nil,
          settingsUI.appSwitcher.assignmentClearHighlightsButton != nil,
          settingsUI.appSwitcher.assignmentStack != nil else {
        profileResult = "result=no_controls"
        return
    }

    let checkedCollectionIDs = selectedSwitcherAssignmentCollectionIDs()
    let runningRecords = profiler.measure("running_records") {
        switcherRunningAppRecords(includeBlocked: true)
    }
    let candidates = profiler.measure("candidate_entries") {
        switcherAssignmentCandidateEntries(runningRecords: runningRecords)
    }
    let availableIDs = Set(candidates.map { $0.0.id })
    highlightedSwitcherAssignmentAppIDs.formIntersection(availableIDs)

    profiler.measure("populate_candidate_grid", metadata: "candidates=\(candidates.count)") {
        settingsUI.appSwitcher.assignmentCandidateGrid.items = candidates.map { entry, application in
            let appEntry = entry
            return SwitcherAppGridItem(
                id: appEntry.id,
                title: appEntry.name,
                icon: switcherIcon(for: application),
                isHighlighted: highlightedSwitcherAssignmentAppIDs.contains(appEntry.id),
                toolTip: "Click to highlight \(appEntry.name) for batch assignment.",
                removeToolTip: nil,
                onActivate: { [weak self] in
                    self?.toggleHighlightedSwitcherAssignmentApp(appEntry)
                },
                onRemove: nil
            )
        }
    }

    profiler.measure("rebuild_collection_checkboxes", metadata: "checked=\(checkedCollectionIDs.count)") {
        rebuildSwitcherAssignmentCollectionCheckboxes(checkedCollectionIDs: checkedCollectionIDs)
    }
    settingsUI.appSwitcher.assignmentToggleAllButton.isEnabled = !settings.configurations.isEmpty
    settingsUI.appSwitcher.assignmentAddHighlightedButton.isEnabled = !highlightedSwitcherAssignmentAppIDs.isEmpty &&
        !settings.configurations.isEmpty
    settingsUI.appSwitcher.assignmentClearHighlightsButton.isEnabled = !highlightedSwitcherAssignmentAppIDs.isEmpty

    profiler.measure("rebuild_assignment_rows") {
        rebuildSwitcherAssignmentRows(runningRecords: runningRecords)
    }
    profiler.measure("schedule_layout") {
        scheduleSettingsTabLayout()
    }
    profileResult = "result=ok candidates=\(candidates.count) highlighted=\(highlightedSwitcherAssignmentAppIDs.count)"
}

@objc func toggleAllSwitcherAssignmentCollections(_ sender: Any?) {
    let switches = switcherAssignmentCollectionSwitches()
    guard !switches.isEmpty else {
        return
    }

    let shouldEnableAll = switches.contains { $0.state != .on }
    for switchControl in switches {
        switchControl.state = shouldEnableAll ? .on : .off
    }
}

func rebuildSwitcherAssignmentCollectionCheckboxes(checkedCollectionIDs: Set<String>) {
    for subview in settingsUI.appSwitcher.assignmentCollectionStack.arrangedSubviews {
        settingsUI.appSwitcher.assignmentCollectionStack.removeArrangedSubview(subview)
        subview.removeFromSuperview()
    }

    settingsUI.appSwitcher.assignmentCollectionStack.addArrangedSubview(switcherAssignmentCollectionSwitchRow(
        title: "Every Collection",
        identifier: Self.switcherEveryCollectionKey,
        isOn: checkedCollectionIDs.contains(Self.switcherEveryCollectionKey),
        toolTip: "Apps assigned here appear in every switcher collection and are hidden from the individual collection sections."
    ))

    for configuration in settings.configurations {
        settingsUI.appSwitcher.assignmentCollectionStack.addArrangedSubview(switcherAssignmentCollectionSwitchRow(
            title: configuration.name,
            identifier: configuration.id.uuidString,
            isOn: checkedCollectionIDs.contains(configuration.id.uuidString),
            toolTip: "Assign the selected app to \(configuration.name)."
        ))
    }
}

func switcherAssignmentCollectionSwitchRow(
    title: String,
    identifier: String,
    isOn: Bool,
    toolTip: String
) -> NSView {
    let switchControl = settingsSwitch()
    switchControl.identifier = NSUserInterfaceItemIdentifier(identifier)
    switchControl.state = isOn ? .on : .off
    return switchRow(title, switchControl: switchControl, toolTip: toolTip)
}

func switcherAssignmentCollectionSwitches() -> [NSSwitch] {
    guard settingsUI.appSwitcher.assignmentCollectionStack != nil else {
        return []
    }
    return settingsUI.appSwitcher.assignmentCollectionStack.arrangedSubviews.compactMap { arrangedSubview in
        if let switchControl = arrangedSubview as? NSSwitch {
            return switchControl
        }
        return arrangedSubview.subviews.compactMap { $0 as? NSSwitch }.first
    }
}
}
