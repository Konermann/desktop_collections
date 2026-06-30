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

func addSwitcherAssignedApp(_ entry: SwitcherKnownApp) {
    var collectionKeys = selectedSwitcherAssignmentCollectionKeys()
    guard !collectionKeys.isEmpty else {
        setStatus("Check at least one collection target first.", isError: true)
        return
    }

    if collectionKeys.contains(Self.switcherEveryCollectionKey) {
        collectionKeys = [Self.switcherEveryCollectionKey]
    } else if isSwitcherApplicationAssignedToEveryCollection(entry.id) {
        setStatus("\(entry.name) is assigned to Every Collection. Remove it there before assigning individual collections.", isError: true)
        return
    }

    var addedNames: [String] = []
    var duplicateNames: [String] = []
    for collectionKey in collectionKeys {
        if addSwitcherApplication(entry, toCollectionKey: collectionKey) {
            addedNames.append(switcherAssignmentTargetName(for: collectionKey))
        } else {
            duplicateNames.append(switcherAssignmentTargetName(for: collectionKey))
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
          !parts[0].isEmpty else {
        refreshSwitcherAssignmentControls()
        return
    }

    removeSwitcherAssignedApp(collectionKey: String(parts[0]), appID: String(parts[1]))
}

func removeSwitcherAssignedApp(collectionKey: String, appID: String) {
    guard let removedEntry = removeSwitcherApplication(id: appID, fromCollectionKey: collectionKey) else {
        refreshSwitcherAssignmentControls()
        return
    }

    store.save(settings)
    refreshSwitcherAssignmentControls()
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
    guard switcherAssignmentCandidateGrid != nil,
          switcherAssignmentCollectionStack != nil,
          switcherAssignmentToggleAllButton != nil,
          switcherAssignmentStack != nil else {
        return
    }

    let checkedCollectionIDs = selectedSwitcherAssignmentCollectionIDs()
    let candidates = switcherAssignmentCandidateEntries()
    switcherAssignmentCandidateGrid.items = candidates.map { entry, application in
        SwitcherAppGridItem(
            id: entry.id,
            title: entry.name,
            icon: application.icon,
            toolTip: "Add \(entry.name) to the checked switcher collection targets.",
            removeToolTip: nil,
            onActivate: { [weak self] in
                self?.addSwitcherAssignedApp(entry)
            },
            onRemove: nil
        )
    }

    rebuildSwitcherAssignmentCollectionCheckboxes(checkedCollectionIDs: checkedCollectionIDs)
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

    let sharedCheckbox = NSButton(checkboxWithTitle: "Every Collection", target: nil, action: nil)
    sharedCheckbox.identifier = NSUserInterfaceItemIdentifier(Self.switcherEveryCollectionKey)
    sharedCheckbox.toolTip = "Apps assigned here appear in every switcher collection and are hidden from the individual collection sections."
    if checkedCollectionIDs.contains(Self.switcherEveryCollectionKey) {
        sharedCheckbox.state = .on
    }
    switcherAssignmentCollectionStack.addArrangedSubview(sharedCheckbox)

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
    Set(selectedSwitcherAssignmentCollectionKeys())
}

func selectedSwitcherAssignmentCollectionKeys() -> [String] {
    switcherAssignmentCollectionCheckboxes().compactMap { checkbox in
        checkbox.state == .on ? checkbox.identifier?.rawValue : nil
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
    let sharedEntries = (collectionApps[Self.switcherEveryCollectionKey] ?? []).sorted(by: sortSwitcherKnownApps)
    let sharedIDs = Set(sharedEntries.map(\.id))
    var didAddAssignedApp = !sharedEntries.isEmpty

    addSwitcherAssignmentBucket(
        title: "Every Collection",
        entries: sharedEntries,
        collectionKey: Self.switcherEveryCollectionKey,
        emptyMessage: "No shared apps."
    )

    for configuration in settings.configurations {
        let entries = (collectionApps[configuration.id.uuidString] ?? [])
            .filter { !sharedIDs.contains($0.id) }
            .sorted(by: sortSwitcherKnownApps)
        guard !entries.isEmpty else {
            continue
        }

        addSwitcherAssignmentBucket(
            title: configuration.name,
            entries: entries,
            collectionKey: configuration.id.uuidString
        )
        didAddAssignedApp = true
    }

    if !didAddAssignedApp {
        let emptyLabel = copyableLabel("No apps assigned. Unknown running apps appear in Collection 1.")
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 12)
        switcherAssignmentStack.addArrangedSubview(emptyLabel)
    }
}

func addSwitcherAssignmentBucket(
    title: String,
    entries: [SwitcherKnownApp],
    collectionKey: String,
    emptyMessage: String = "No apps assigned."
) {
    let bucket = NSStackView()
    bucket.orientation = .vertical
    bucket.alignment = .leading
    bucket.spacing = 5
    bucket.translatesAutoresizingMaskIntoConstraints = false

    let collectionLabel = copyableLabel(title)
    collectionLabel.font = .systemFont(ofSize: 12, weight: .semibold)
    collectionLabel.textColor = .secondaryLabelColor
    bucket.addArrangedSubview(collectionLabel)

    let grid = SwitcherAppGridView()
    grid.emptyMessage = emptyMessage
    grid.items = entries.map { entry in
        SwitcherAppGridItem(
            id: entry.id,
            title: entry.name,
            icon: switcherIcon(for: entry),
            toolTip: "\(entry.name)\n\(entry.id)",
            removeToolTip: "Remove \(entry.name) from \(title).",
            onActivate: nil,
            onRemove: { [weak self] in
                self?.removeSwitcherAssignedApp(collectionKey: collectionKey, appID: entry.id)
            }
        )
    }

    bucket.addArrangedSubview(grid)
    grid.widthAnchor.constraint(equalTo: bucket.widthAnchor).isActive = true

    switcherAssignmentStack.addArrangedSubview(bucket)
    bucket.widthAnchor.constraint(equalTo: switcherAssignmentStack.widthAnchor).isActive = true
}

func switcherAssignmentTargetName(for collectionKey: String) -> String {
    if collectionKey == Self.switcherEveryCollectionKey {
        return "Every Collection"
    }

    return settings.configurations.first { $0.id.uuidString == collectionKey }?.name ?? "this collection"
}

func switcherIcon(for entry: SwitcherKnownApp) -> NSImage {
    if let runningApplication = runningSwitcherApplications(includeBlocked: true).first(where: {
        switcherAppIdentifier(for: $0) == entry.id
    }), let icon = runningApplication.icon {
        return icon
    }

    if let bundleURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: entry.id) {
        return NSWorkspace.shared.icon(forFile: bundleURL.path)
    }

    if FileManager.default.fileExists(atPath: entry.id) {
        return NSWorkspace.shared.icon(forFile: entry.id)
    }

    return NSImage(named: NSImage.applicationIconName) ?? NSImage(size: NSSize(width: 48, height: 48))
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
        let emptyLabel = copyableLabel("No hidden apps.")
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.font = .systemFont(ofSize: 12)
        switcherBlocklistStack.addArrangedSubview(emptyLabel)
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
