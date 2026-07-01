import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppCoordinator {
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
    guard settingsUI.appSwitcher.assignmentStack != nil else {
        return
    }

    for subview in settingsUI.appSwitcher.assignmentStack.arrangedSubviews {
        settingsUI.appSwitcher.assignmentStack.removeArrangedSubview(subview)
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
        settingsUI.appSwitcher.assignmentStack.addArrangedSubview(emptyLabel)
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

    settingsUI.appSwitcher.assignmentStack.addArrangedSubview(bucket)
    bucket.widthAnchor.constraint(equalTo: settingsUI.appSwitcher.assignmentStack.widthAnchor).isActive = true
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
}
