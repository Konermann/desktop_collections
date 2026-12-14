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
            let name = app.switcherCoordinator.appIdentityLookupController.switcherOriginalName(for: record)
            return (
                SwitcherKnownApp(id: record.id, name: record.usesRuntimeIdentifier ?
                    "\(name) (PID \(record.application.processIdentifier))" : name),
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
        return entriesByID.values.sorted {
            displayEntry($0).name.localizedStandardCompare(displayEntry($1).name) == .orderedAscending
        }
    }

    func allConfiguredSwitcherEntries() -> [SwitcherKnownApp] {
        var entriesByID: [String: SwitcherKnownApp] = [:]
        func include(_ entry: SwitcherKnownApp) {
            entriesByID[entry.id] = entriesByID[entry.id] ?? entry
        }

        for entry in (app.settings.switcherCollectionApps ?? [:]).values.joined() {
            include(entry)
        }
        for entry in app.settings.switcherWindowPerCollectionApps ?? [] {
            include(entry)
        }
        for entry in app.settings.switcherAllDesktopsApps ?? [] {
            include(entry)
        }
        for entry in app.settings.switcherBlocklist ?? [] {
            include(SwitcherKnownApp(id: entry.id, name: entry.name))
        }
        for (id, name) in app.settings.switcherAppDisplayNames ?? [:] {
            include(SwitcherKnownApp(id: id, name: name))
        }
        for browser in app.settings.configurations.compactMap(\.preferredBrowser) {
            include(SwitcherKnownApp(id: browser.id, name: browser.name))
        }
        for editor in app.settings.configurations.compactMap(\.preferredCodeEditor) {
            include(SwitcherKnownApp(id: editor.id, name: editor.name))
        }
        if let browser = app.settings.linkRoutingFallbackBrowser {
            include(SwitcherKnownApp(id: browser.id, name: browser.name))
        }
        if let editor = app.settings.codeLinkRoutingFallbackEditor {
            include(SwitcherKnownApp(id: editor.id, name: editor.name))
        }
        for target in app.settings.appLinkTargets ?? [] {
            include(SwitcherKnownApp(id: target.application.id, name: target.application.name))
        }

        return entriesByID.values.sorted {
            displayEntry($0).name.localizedStandardCompare(displayEntry($1).name) == .orderedAscending
        }
    }

    func rebuildWindowPerCollectionGrid(runningRecords: [SwitcherRunningAppRecord]) {
        guard app.settingsUI.appSwitcher.windowPerCollectionGrid != nil else {
            return
        }

        app.settingsUI.appSwitcher.windowPerCollectionGrid.items = allSwitcherAssignedEntries().map { entry in
            let displayedEntry = displayEntry(entry)
            let isEnabled = app.settingsService.isSwitcherApplicationWindowPerCollection(entry.id)
            return SwitcherAppGridItem(
                id: entry.id,
                title: displayedEntry.name,
                icon: switcherIcon(for: entry, runningRecords: runningRecords),
                isHighlighted: isEnabled,
                isRunning: switcherIsRunning(entry, runningRecords: runningRecords),
                toolTip: isEnabled ?
                    "\(displayedEntry.name) uses one window per collection. Click to use normal app activation." :
                    "\(displayedEntry.name) uses normal app activation. Click to create one window per collection.",
                removeToolTip: nil,
                renameToolTip: "Rename \(displayedEntry.name) in Desktop Collections.",
                onActivate: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController
                        .toggleWindowPerCollectionApp(entry)
                },
                onRename: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController.renameSwitcherApplication(entry)
                },
                onRemove: nil
            )
        }
    }

    func rebuildConfiguredAppsGrid(runningRecords: [SwitcherRunningAppRecord]) {
        guard app.settingsUI.appSwitcher.configuredAppsGrid != nil else {
            return
        }

        app.settingsUI.appSwitcher.configuredAppsGrid.items = allConfiguredSwitcherEntries().map { entry in
            let displayedEntry = displayEntry(entry)
            return SwitcherAppGridItem(
                id: entry.id,
                title: displayedEntry.name,
                icon: switcherIcon(for: entry, runningRecords: runningRecords),
                isRunning: switcherIsRunning(entry, runningRecords: runningRecords),
                toolTip: "\(displayedEntry.name)\n\(entry.id)",
                removeToolTip: "Forget \(displayedEntry.name) everywhere in Desktop Collections.",
                renameToolTip: "Rename \(displayedEntry.name) in Desktop Collections.",
                onActivate: nil,
                onRename: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController.renameSwitcherApplication(entry)
                },
                onRemove: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController
                        .confirmForgetSwitcherApplication(entry)
                }
            )
        }
    }

    func rebuildAllDesktopsGrid(runningRecords: [SwitcherRunningAppRecord]) {
        guard app.settingsUI.appSwitcher.allDesktopsGrid != nil else {
            return
        }

        app.settingsUI.appSwitcher.allDesktopsGrid.items = allSwitcherAssignedEntries().map { entry in
            let displayedEntry = displayEntry(entry)
            let isEnabled = app.settingsService.isSwitcherApplicationAssignedToAllDesktops(entry.id)
            return SwitcherAppGridItem(
                id: entry.id,
                title: displayedEntry.name,
                icon: switcherIcon(for: entry, runningRecords: runningRecords),
                isHighlighted: isEnabled,
                isRunning: switcherIsRunning(entry, runningRecords: runningRecords),
                toolTip: isEnabled ?
                    "\(displayedEntry.name) is treated as assigned to All Desktops. Click to disable." :
                    "Mark \(displayedEntry.name) as assigned to All Desktops in the Dock.",
                removeToolTip: nil,
                renameToolTip: "Rename \(displayedEntry.name) in Desktop Collections.",
                onActivate: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController
                        .toggleAllDesktopsApp(entry)
                },
                onRename: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController.renameSwitcherApplication(entry)
                },
                onRemove: nil
            )
        }
    }

    func rebuildSwitcherAssignmentRows(runningRecords: [SwitcherRunningAppRecord]? = nil) {
        guard let rowsStack = app.settingsUI.appSwitcher.assignmentRowsStack else {
            return
        }

        for subview in app.settingsUI.appSwitcher.assignmentRowViews {
            rowsStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        app.settingsUI.appSwitcher.assignmentRowViews.removeAll()
        app.settingsUI.appSwitcher.assignmentBucketGrids.removeAll()

        let collectionApps = app.settings.switcherCollectionApps ?? [:]
        let iconRecords = runningRecords ?? app.switcherCoordinator.discoveryController.switcherRunningAppRecords(includeBlocked: true)
        let sharedEntries = (collectionApps[AppCoordinator.switcherQuickAccessKey] ?? [])
            .sorted(by: SettingsService.sortSwitcherKnownApps)
        let searchOnlyEntries = (collectionApps[AppCoordinator.switcherSearchOnlyKey] ?? [])
            .sorted(by: SettingsService.sortSwitcherKnownApps)
        var didAddAssignedApp = !sharedEntries.isEmpty || !searchOnlyEntries.isEmpty

        addSwitcherAssignmentBucket(
            title: "Every Collection (Quick Access)",
            entries: sharedEntries,
            collectionKey: AppCoordinator.switcherQuickAccessKey,
            runningRecords: iconRecords,
            emptyMessage: "No quick-access apps."
        )

        addSwitcherAssignmentBucket(
            title: "Search Only",
            entries: searchOnlyEntries,
            collectionKey: AppCoordinator.switcherSearchOnlyKey,
            runningRecords: iconRecords,
            emptyMessage: "No search-only apps."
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
            insertAssignmentRowView(emptyLabel)
        }
    }

    func addSwitcherAssignmentBucket(
        title: String,
        entries: [SwitcherKnownApp],
        collectionKey: String,
        runningRecords: [SwitcherRunningAppRecord],
        emptyMessage: String = "No apps assigned."
    ) {
        let displayedEntryByID = Dictionary(uniqueKeysWithValues: entries.map { entry in
            (entry.id, displayEntry(entry))
        })
        let collectionLabel = copyableLabel(title)
        collectionLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        collectionLabel.textColor = .secondaryLabelColor
        insertAssignmentRowView(collectionLabel)

        let grid = SwitcherAppGridView()
        grid.emptyMessage = emptyMessage
        grid.items = entries.map { entry in
            let appID = entry.id
            let displayedEntry = displayedEntryByID[entry.id] ?? entry
            let appName = displayedEntry.name
            let targetKey = collectionKey
            return SwitcherAppGridItem(
                id: appID,
                title: appName,
                icon: switcherIcon(for: entry, runningRecords: runningRecords),
                isRunning: switcherIsRunning(entry, runningRecords: runningRecords),
                toolTip: "\(appName)\n\(appID)",
                removeToolTip: "Remove \(appName) from \(title).",
                renameToolTip: "Rename \(appName) in Desktop Collections.",
                onActivate: nil,
                onRename: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController.renameSwitcherApplication(displayedEntry)
                },
                onRemove: { [weak self] in
                    self?.app.switcherCoordinator.assignmentActionsController.removeSwitcherAssignedApp(
                        collectionKey: targetKey,
                        appID: appID
                    )
                }
            )
        }

        insertAssignmentRowView(grid)
        grid.widthAnchor.constraint(equalTo: app.settingsUI.appSwitcher.assignmentRowsStack.widthAnchor).isActive = true
        app.settingsUI.appSwitcher.assignmentRowsStack.setCustomSpacing(5, after: collectionLabel)
        app.settingsUI.appSwitcher.assignmentBucketGrids.append(grid)
    }

    private func displayEntry(_ entry: SwitcherKnownApp) -> SwitcherKnownApp {
        SwitcherKnownApp(
            id: entry.id,
            name: app.switcherCoordinator.appIdentityLookupController.switcherDisplayName(for: entry)
        )
    }

    private func insertAssignmentRowView(_ view: NSView) {
        guard let rowsStack = app.settingsUI.appSwitcher.assignmentRowsStack else {
            return
        }
        rowsStack.addArrangedSubview(view)
        app.settingsUI.appSwitcher.assignmentRowViews.append(view)
    }

    func switcherAssignmentTargetName(for collectionKey: String) -> String {
        if collectionKey == AppCoordinator.switcherQuickAccessKey {
            return "Every Collection (Quick Access)"
        }
        if collectionKey == AppCoordinator.switcherSearchOnlyKey {
            return "Search Only"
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
               let cached = SwitcherIconCache.shared.icon(forFilePath: iconPath) {
                return cached
            }
            if let icon = SwitcherIconCache.shared.icon(forApplication: record.application) {
                return icon
            }
        }

        if let shortcut = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps().first(where: {
            $0.bundleID == entry.id || $0.bundlePath == entry.id
        }),
           let cached = SwitcherIconCache.shared.icon(forFilePath: shortcut.bundlePath) {
            return cached
        }

        if let launchPath = app.switcherCoordinator.appIdentityLookupController.switcherLaunchURL(for: entry)?.path,
           let cached = SwitcherIconCache.shared.icon(forFilePath: launchPath) {
            return cached
        }

        if let cached = SwitcherIconCache.shared.icon(forFilePath: entry.id) {
            return cached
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
