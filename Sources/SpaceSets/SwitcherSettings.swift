import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
var isSwitcherAutoHighlightEnabled: Bool {
    settings.switcherAutoHighlight ?? false
}

var shouldApplySwitcherCollectionWhileBrowsing: Bool {
    settings.switcherApplyCollectionWhileBrowsing ?? false
}

var currentSwitcherEverywhereAppsDisplayMode: SwitcherEverywhereAppsDisplayMode {
    if let mode = settings.switcherEverywhereAppsDisplayMode {
        return mode
    }

    return (settings.switcherHideEveryCollectionAppsInViewer ?? true) ?
        .hidden :
        .mergedIntoCollections
}

var shouldReopenRunningAppsWithoutWindows: Bool {
    settings.switcherReopenRunningAppsWithoutWindows ?? true
}

@objc func toggleSwitcherAutoHighlight(_ sender: Any?) {
    let isEnabled = switcherAutoHighlightCheckbox?.state == .on
    settings.switcherAutoHighlight = isEnabled
    store.save(settings)
    if !isEnabled {
        switcherPreviewedApplication = nil
    }
    setStatus(isEnabled ? "Auto highlight enabled." : "Auto highlight disabled.")
}

@objc func toggleSwitcherApplyCollectionWhileBrowsing(_ sender: Any?) {
    let isEnabled = switcherApplyCollectionWhileBrowsingCheckbox?.state == .on
    settings.switcherApplyCollectionWhileBrowsing = isEnabled
    store.save(settings)
    setStatus(isEnabled ? "Switcher Up/Down applies collections immediately." : "Switcher Up/Down only selects collections.")
}

@objc func changeSwitcherEverywhereAppsDisplayMode(_ sender: Any?) {
    let rawValue = switcherEverywhereAppsDisplayModePopup?.selectedItem?.representedObject as? String
    let mode = rawValue.flatMap(SwitcherEverywhereAppsDisplayMode.init(rawValue:)) ?? .hidden
    settings.switcherEverywhereAppsDisplayMode = mode
    settings.switcherHideEveryCollectionAppsInViewer = mode == .hidden
    store.save(settings)
    refreshVisibleSwitcherAfterAssignmentChange()
    setStatus(mode.statusText)
}

@objc func toggleSwitcherReopenRunningAppsWithoutWindows(_ sender: Any?) {
    let isEnabled = switcherReopenRunningAppsWithoutWindowsCheckbox?.state == .on
    settings.switcherReopenRunningAppsWithoutWindows = isEnabled
    store.save(settings)
    setStatus(isEnabled ? "Running apps without visible windows will be reopened." : "Running apps without visible windows will only be activated.")
}

func refreshSwitcherAutoHighlightControl() {
    guard switcherAutoHighlightCheckbox != nil else {
        return
    }
    switcherAutoHighlightCheckbox.state = isSwitcherAutoHighlightEnabled ? .on : .off
}

func refreshSwitcherCollectionBrowsingControl() {
    guard switcherApplyCollectionWhileBrowsingCheckbox != nil else {
        return
    }
    switcherApplyCollectionWhileBrowsingCheckbox.state = shouldApplySwitcherCollectionWhileBrowsing ? .on : .off
}

func refreshSwitcherViewerSharedAppsControl() {
    guard switcherEverywhereAppsDisplayModePopup != nil else {
        return
    }
    let mode = currentSwitcherEverywhereAppsDisplayMode
    switcherEverywhereAppsDisplayModePopup.selectItem(withTitle: mode.title)
}

func refreshSwitcherReopenWithoutWindowsControl() {
    guard switcherReopenRunningAppsWithoutWindowsCheckbox != nil else {
        return
    }
    switcherReopenRunningAppsWithoutWindowsCheckbox.state = shouldReopenRunningAppsWithoutWindows ? .on : .off
}

@objc func refreshSwitcherBlocklistOptions(_ sender: Any?) {
    clearSwitcherAppIdentityCaches()
    refreshSwitcherBlocklistControls()
    setStatus("Switcher app list refreshed.")
}

@objc func refreshSwitcherAssignmentOptions(_ sender: Any?) {
    clearSwitcherAppIdentityCaches()
    refreshSwitcherAssignmentControls()
    setStatus("Switcher assignment app list refreshed.")
}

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
        store.save(settings)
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
    preserveSelectedSettingsTabScrollPosition()
    guard let removedEntry = removeSwitcherApplication(id: appID, fromCollectionKey: collectionKey) else {
        refreshSwitcherAssignmentControls()
        restorePendingSettingsTabScrollPositionIfNeeded()
        return
    }

    store.save(settings)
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

func refreshSwitcherBlocklistControls() {
    let profiler = SpaceSetsProfiler("SettingsWindow.refreshSwitcherBlocklist")
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    guard switcherBlocklistPopup != nil,
          switcherBlocklistAddButton != nil,
          switcherBlocklistStack != nil else {
        profileResult = "result=no_controls"
        return
    }

    switcherBlocklistPopup.removeAllItems()
    let candidates = profiler.measure("candidate_entries") {
        switcherBlocklistCandidateEntries()
    }
    if candidates.isEmpty {
        switcherBlocklistPopup.addItem(withTitle: "No visible apps to hide")
        switcherBlocklistPopup.isEnabled = false
        switcherBlocklistAddButton.isEnabled = false
    } else {
        profiler.measure("populate_popup", metadata: "candidates=\(candidates.count)") {
            for (entry, application) in candidates {
                switcherBlocklistPopup.addItem(withTitle: entry.name)
                let item = switcherBlocklistPopup.lastItem
                item?.representedObject = entry
                item?.image = switcherIcon(for: application)
            }
        }
        switcherBlocklistPopup.isEnabled = true
        switcherBlocklistAddButton.isEnabled = true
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

    guard switcherAssignmentCandidateGrid != nil,
          switcherAssignmentCollectionStack != nil,
          switcherAssignmentToggleAllButton != nil,
          switcherAssignmentAddHighlightedButton != nil,
          switcherAssignmentClearHighlightsButton != nil,
          switcherAssignmentStack != nil else {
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
        switcherAssignmentCandidateGrid.items = candidates.map { entry, application in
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
    switcherAssignmentToggleAllButton.isEnabled = !settings.configurations.isEmpty
    switcherAssignmentAddHighlightedButton.isEnabled = !highlightedSwitcherAssignmentAppIDs.isEmpty &&
        !settings.configurations.isEmpty
    switcherAssignmentClearHighlightsButton.isEnabled = !highlightedSwitcherAssignmentAppIDs.isEmpty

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
    for subview in switcherAssignmentCollectionStack.arrangedSubviews {
        switcherAssignmentCollectionStack.removeArrangedSubview(subview)
        subview.removeFromSuperview()
    }

    switcherAssignmentCollectionStack.addArrangedSubview(switcherAssignmentCollectionSwitchRow(
        title: "Every Collection",
        identifier: Self.switcherEveryCollectionKey,
        isOn: checkedCollectionIDs.contains(Self.switcherEveryCollectionKey),
        toolTip: "Apps assigned here appear in every switcher collection and are hidden from the individual collection sections."
    ))

    for configuration in settings.configurations {
        switcherAssignmentCollectionStack.addArrangedSubview(switcherAssignmentCollectionSwitchRow(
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
    guard switcherAssignmentCollectionStack != nil else {
        return []
    }
    return switcherAssignmentCollectionStack.arrangedSubviews.compactMap { arrangedSubview in
        if let switchControl = arrangedSubview as? NSSwitch {
            return switchControl
        }
        return arrangedSubview.subviews.compactMap { $0 as? NSSwitch }.first
    }
}

func selectedSwitcherAssignmentCollectionIDs() -> Set<String> {
    Set(selectedSwitcherAssignmentCollectionKeys())
}

func selectedSwitcherAssignmentCollectionKeys() -> [String] {
    switcherAssignmentCollectionSwitches().compactMap { switchControl in
        switchControl.state == .on ? switchControl.identifier?.rawValue : nil
    }
}

func switcherAssignmentCandidateEntries() -> [(SwitcherKnownApp, NSRunningApplication)] {
    switcherAssignmentCandidateEntries(runningRecords: switcherRunningAppRecords(includeBlocked: true))
}

func switcherAssignmentCandidateEntries(runningRecords: [SwitcherRunningAppRecord]) -> [(SwitcherKnownApp, NSRunningApplication)] {
    let blockedIDs = Set(currentSwitcherBlocklist.map(\.id))
    let records = runningRecords
        .filter { !switcherRecord($0, isAssignedBy: blockedIDs, runningRecords: runningRecords) }
        .sorted { sortSwitcherApplications($0.application, $1.application) }
    logSwitcherDuplicateAppRecords(records, context: "assignment candidates")
    return records.map { record in
        (
            SwitcherKnownApp(id: record.id, name: switcherAppName(for: record)),
            record.application
        )
    }
}

func highlightedSwitcherAssignmentEntries() -> [SwitcherKnownApp] {
    switcherAssignmentCandidateEntries()
        .map(\.0)
        .filter { highlightedSwitcherAssignmentAppIDs.contains($0.id) }
}

func rebuildSwitcherAssignmentRows(runningRecords: [SwitcherRunningAppRecord]? = nil) {
    guard switcherAssignmentStack != nil else {
        return
    }

    for subview in switcherAssignmentStack.arrangedSubviews {
        switcherAssignmentStack.removeArrangedSubview(subview)
        subview.removeFromSuperview()
    }

    let collectionApps = settings.switcherCollectionApps ?? [:]
    let iconRecords = runningRecords ?? switcherRunningAppRecords(includeBlocked: true)
    let sharedEntries = (collectionApps[Self.switcherEveryCollectionKey] ?? []).sorted(by: sortSwitcherKnownApps)
    let sharedIDs = Set(sharedEntries.map(\.id))
    var didAddAssignedApp = !sharedEntries.isEmpty

    addSwitcherAssignmentBucket(
        title: "Every Collection",
        entries: sharedEntries,
        collectionKey: Self.switcherEveryCollectionKey,
        runningRecords: iconRecords,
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
            collectionKey: configuration.id.uuidString,
            runningRecords: iconRecords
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
    runningRecords: [SwitcherRunningAppRecord],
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
        let appID = entry.id
        let appName = entry.name
        let targetKey = collectionKey
        return SwitcherAppGridItem(
            id: appID,
            title: appName,
            icon: switcherIcon(for: entry, runningRecords: runningRecords),
            toolTip: "\(appName)\n\(appID)",
            removeToolTip: "Remove \(appName) from \(title).",
            onActivate: nil,
            onRemove: { [weak self] in
                self?.removeSwitcherAssignedApp(collectionKey: targetKey, appID: appID)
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
    switcherIcon(for: entry, runningRecords: switcherRunningAppRecords(includeBlocked: true))
}

func switcherIcon(for entry: SwitcherKnownApp, runningRecords: [SwitcherRunningAppRecord]) -> NSImage {
    if let record = runningRecords.first(where: { $0.aliases.contains(entry.id) }) {
        if let iconPath = record.iconPathOverride,
           FileManager.default.fileExists(atPath: iconPath) {
            return NSWorkspace.shared.icon(forFile: iconPath)
        }
        if let icon = record.application.icon {
            return icon
        }
    }

    if let shortcut = parallShortcutApps().first(where: {
        $0.bundleID == entry.id || $0.bundlePath == entry.id
    }) {
        return NSWorkspace.shared.icon(forFile: shortcut.bundlePath)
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
