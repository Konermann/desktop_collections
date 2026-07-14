import AppKit
import Foundation

final class SwitcherAssignmentRowsController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func selectedSwitcherAssignmentCollectionIDs() -> Set<String> {
        Set(selectedSwitcherAssignmentCollectionKeys())
    }

    func selectedSwitcherAssignmentCollectionKeys() -> [String] {
        app.switcherCoordinator.assignmentControlsController.switcherAssignmentCollectionSwitches().compactMap { switchControl in
            switchControl.state == .on ? switchControl.identifier?.rawValue : nil
        }
    }

    func switcherAssignmentCandidateEntries() -> [(SwitcherKnownApp, NSRunningApplication)] {
        switcherAssignmentCandidateEntries(
            runningRecords: app.switcherCoordinator.discoveryController.switcherRunningAppRecords(includeBlocked: true)
        )
    }

    func switcherAssignmentCandidateEntries(runningRecords: [SwitcherRunningAppRecord]) -> [(SwitcherKnownApp, NSRunningApplication)] {
        let blockedIDs = Set(app.switcherCoordinator.appIdentityLookupController.currentSwitcherBlocklist.map(\.id))
        let records = app.switcherCoordinator.appIdentityLookupController.sortedCandidateRecords(
            in: runningRecords,
            excluding: blockedIDs
        )
        app.switcherCoordinator.discoveryDiagnosticsController.logSwitcherDuplicateAppRecords(records, context: "assignment candidates")
        return records.map { record in
            (
                SwitcherKnownApp(id: record.id, name: app.switcherCoordinator.appIdentityLookupController.switcherAppName(for: record)),
                record.application
            )
        }
    }

    func highlightedSwitcherAssignmentEntries() -> [SwitcherKnownApp] {
        switcherAssignmentCandidateEntries()
            .map(\.0)
            .filter { app.switcherCoordinator.highlightedAssignmentAppIDs.contains($0.id) }
    }

    func allSwitcherAssignedEntries() -> [SwitcherKnownApp] {
        var entriesByID: [String: SwitcherKnownApp] = [:]
        for entry in (app.settings.switcherCollectionApps ?? [:]).values.joined() {
            entriesByID[entry.id] = entry
        }
        return entriesByID.values.sorted(by: SettingsService.sortSwitcherKnownApps)
    }

    func rebuildWindowPerCollectionGrid(runningRecords: [SwitcherRunningAppRecord]) {
        guard app.settingsUI.appSwitcher.windowPerCollectionGrid != nil else {
            return
        }

        app.settingsUI.appSwitcher.windowPerCollectionGrid.items = allSwitcherAssignedEntries().map { entry in
            let isEnabled = app.settingsService.isSwitcherApplicationWindowPerCollection(entry.id)
            return SwitcherAppGridItem(
                id: entry.id,
                title: entry.name,
                icon: switcherIcon(for: entry, runningRecords: runningRecords),
                isHighlighted: isEnabled,
                isRunning: switcherIsRunning(entry, runningRecords: runningRecords),
                toolTip: isEnabled ?
                    "\(entry.name) uses one window per collection. Click to use normal app activation." :
                    "\(entry.name) uses normal app activation. Click to create one window per collection.",
                removeToolTip: nil,
                onActivate: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController
                        .toggleWindowPerCollectionApp(entry)
                },
                onRemove: nil
            )
        }
    }

    func rebuildSwitcherAssignmentRows(runningRecords: [SwitcherRunningAppRecord]? = nil) {
        guard app.settingsUI.appSwitcher.assignmentStack != nil else {
            return
        }

        for subview in app.settingsUI.appSwitcher.assignmentStack.arrangedSubviews {
            app.settingsUI.appSwitcher.assignmentStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        app.settingsUI.appSwitcher.assignmentBucketGrids.removeAll()

        let collectionApps = app.settings.switcherCollectionApps ?? [:]
        let iconRecords = runningRecords ?? app.switcherCoordinator.discoveryController.switcherRunningAppRecords(includeBlocked: true)
        let sharedEntries = (collectionApps[AppCoordinator.switcherQuickAccessKey] ?? [])
            .sorted(by: SettingsService.sortSwitcherKnownApps)
        var didAddAssignedApp = !sharedEntries.isEmpty

        addSwitcherAssignmentBucket(
            title: "Every Collection (Quick Access)",
            entries: sharedEntries,
            collectionKey: AppCoordinator.switcherQuickAccessKey,
            runningRecords: iconRecords,
            emptyMessage: "No quick-access apps."
        )

        for configuration in app.settings.configurations {
            let entries = (collectionApps[configuration.id.uuidString] ?? [])
                .sorted(by: SettingsService.sortSwitcherKnownApps)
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
            app.settingsUI.appSwitcher.assignmentStack.addArrangedSubview(emptyLabel)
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
                isRunning: switcherIsRunning(entry, runningRecords: runningRecords),
                toolTip: "\(appName)\n\(appID)",
                removeToolTip: "Remove \(appName) from \(title).",
                onActivate: nil,
                onRemove: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController.removeSwitcherAssignedApp(
                        collectionKey: targetKey,
                        appID: appID
                    )
                }
            )
        }

        bucket.addArrangedSubview(grid)
        grid.widthAnchor.constraint(equalTo: bucket.widthAnchor).isActive = true
        app.settingsUI.appSwitcher.assignmentBucketGrids.append(grid)

        app.settingsUI.appSwitcher.assignmentStack.addArrangedSubview(bucket)
        bucket.widthAnchor.constraint(equalTo: app.settingsUI.appSwitcher.assignmentStack.widthAnchor).isActive = true
    }

    func switcherAssignmentTargetName(for collectionKey: String) -> String {
        if collectionKey == AppCoordinator.switcherQuickAccessKey {
            return "Every Collection (Quick Access)"
        }

        return app.settings.configurations.first { $0.id.uuidString == collectionKey }?.name ?? "this collection"
    }

    func switcherIcon(for entry: SwitcherKnownApp) -> NSImage {
        switcherIcon(
            for: entry,
            runningRecords: app.switcherCoordinator.discoveryController.switcherRunningAppRecords(includeBlocked: true)
        )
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

        if let shortcut = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps().first(where: {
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

    private func switcherIsRunning(
        _ entry: SwitcherKnownApp,
        runningRecords: [SwitcherRunningAppRecord]
    ) -> Bool {
        app.switcherCoordinator.appIdentityLookupController.switcherRunningRecord(
            forStoredID: entry.id,
            runningRecords: runningRecords
        ) != nil
    }
}
