import AppKit
import Foundation

final class SwitcherDiscoveryController {
    private struct PendingSwitcherRunningAppRecord {
        var id: String
        var stableID: String
        var aliases: Set<String>
        var application: NSRunningApplication
        var displayNameOverride: String?
        var iconPathOverride: String?
    }

    private unowned let app: AppCoordinator
    let regularApplications = RegularApplicationList()

    init(app: AppCoordinator) {
        self.app = app
    }

    func availableSwitcherCollectionModel(includeBlocked: Bool = false) -> SwitcherCollectionModel {
        let blockedIDs = includeBlocked ?
            Set<String>() :
            Set(app.switcherCoordinator.appIdentityLookupController.currentSwitcherBlocklist.map(\.id))
        let cachedRunningRecords = app.switcherCoordinator.settingsAppSnapshotController.snapshot().runningRecords
        let runningRecords = includeBlocked ?
            cachedRunningRecords :
            app.switcherCoordinator.appIdentityLookupController.recordsNotAssigned(
                in: cachedRunningRecords,
                storedIDs: blockedIDs
            )
        app.switcherCoordinator.discoveryDiagnosticsController.logSwitcherDuplicateAppRecords(
            runningRecords,
            context: "collection rows"
        )
        let runningItems = runningRecords.map { record in
            SwitcherModelRunningItem(
                id: record.id,
                aliases: record.aliases,
                item: app.switcherCoordinator.appIdentityLookupController.switcherItem(for: record)
            )
        }

        let collectionApps = app.settings.switcherCollectionApps ?? [:]
        let usageOrder = app.switcherCoordinator.appUsageOrder
        var usageScoreByPID: [pid_t: TimeInterval] = [:]
        usageScoreByPID.reserveCapacity(runningRecords.count)
        for record in runningRecords {
            let pid = record.application.processIdentifier
            if let score = usageOrder[record.stableID] ?? usageOrder[record.id] {
                usageScoreByPID[pid] = score
            }
        }

        return DesktopCollectionsProfiler.measure("Switcher.buildCollectionModel", thresholdMs: 5) {
            SwitcherModelBuilder(
                configurations: app.settings.configurations,
                collectionApps: collectionApps,
                blockedIDs: blockedIDs,
                includeBlocked: includeBlocked,
                runningItems: runningItems,
                everywhereMode: app.switcherCoordinator.optionsController.currentEverywhereAppsDisplayMode,
                quickAccessKey: AppCoordinator.switcherQuickAccessKey,
                searchOnlyKey: AppCoordinator.switcherSearchOnlyKey,
                allDesktopsAppIDs: Set((app.settings.switcherAllDesktopsApps ?? []).map(\.id)),
                everywhereConfiguration: everywhereSwitcherConfiguration(),
                itemForStoredApp: { entry, runningItem in
                    if let runningItem {
                        return runningItem.item
                    }

                    let launchURL = self.app.switcherCoordinator.appIdentityLookupController.switcherLaunchURL(for: entry)
                    return SwitcherItem(
                        id: entry.id,
                        name: self.app.switcherCoordinator.appIdentityLookupController
                            .switcherDisplayName(for: entry),
                        application: nil,
                        launchURL: launchURL,
                        iconPath: launchURL?.path
                    )
                },
                sortItems: { lhs, rhs in
                    let lhsUsage = lhs.application.flatMap { usageScoreByPID[$0.processIdentifier] } ??
                        usageOrder[lhs.id] ?? 0
                    let rhsUsage = rhs.application.flatMap { usageScoreByPID[$0.processIdentifier] } ??
                        usageOrder[rhs.id] ?? 0
                    if lhsUsage != rhsUsage {
                        return lhsUsage > rhsUsage
                    }
                    if lhs.isRunning != rhs.isRunning {
                        return lhs.isRunning
                    }
                    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
                },
                identityQueryForStoredID: { storedID in
                    self.app.switcherCoordinator.appIdentityLookupController.switcherIdentityQuery(
                        forStoredID: storedID
                    )
                }
            ).buildModel()
        }
    }

    func prewarmSwitcherIcons(from model: SwitcherCollectionModel? = nil) {
        let sourceModel = model ?? availableSwitcherCollectionModel()
        let selectedRowIndex = SwitcherRowDisplayPlanner.selectedConfigurationRowIndex(
            rows: sourceModel.rows,
            selectedConfigurationID: app.settings.selectedConfigurationID
        )
        let displayed = SwitcherRowDisplayPlanner.displayedRows(
            rows: sourceModel.rows,
            selectedIndex: selectedRowIndex,
            returnIndexFromEverywhere: nil,
            selectedConfigurationID: app.settings.selectedConfigurationID
        )
        var paths: [String] = []
        for plan in displayed where sourceModel.rows.indices.contains(plan.rowIndex) {
            for item in sourceModel.rows[plan.rowIndex].items {
                if let path = SwitcherIconSourceResolver.preferredPath(for: item) {
                    paths.append(path)
                }
            }
        }
        for item in sourceModel.everywhereItems {
            if let path = SwitcherIconSourceResolver.preferredPath(for: item) {
                paths.append(path)
            }
        }
        SwitcherIconCache.shared.prewarm(filePaths: paths, maxCount: 32)
    }

    func everywhereSwitcherConfiguration() -> DesktopConfiguration {
        DesktopConfiguration(
            id: AppCoordinator.switcherEverywhereRowID,
            name: "Quick Access",
            assignments: [:]
        )
    }

    /// For links, which can arrive while the app they belong to is still starting.
    func findRunningApplication(
        _ search: ([SwitcherRunningAppRecord]) -> NSRunningApplication?
    ) -> NSRunningApplication? {
        if let application = search(switcherRunningAppRecords(includeBlocked: true)) {
            return application
        }
        return regularApplications.refresh() ? search(switcherRunningAppRecords(includeBlocked: true)) : nil
    }

    func switcherRunningAppRecords(includeBlocked: Bool = false) -> [SwitcherRunningAppRecord] {
        let records = makeSwitcherRunningAppRecords(from: regularApplications.current())
        guard !includeBlocked else {
            return records
        }

        let blockedIDs = Set(app.switcherCoordinator.appIdentityLookupController.currentSwitcherBlocklist.map(\.id))
        return app.switcherCoordinator.appIdentityLookupController.recordsNotAssigned(
            in: records,
            storedIDs: blockedIDs
        )
    }

    func makeSwitcherRunningAppRecords(from applications: [NSRunningApplication]) -> [SwitcherRunningAppRecord] {
        let parallShortcuts = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        let stableIDsByPID = applications.reduce(into: [pid_t: String]()) { result, application in
            guard let stableID = app.switcherCoordinator.appIdentityLookupController.switcherAppIdentifier(
                for: application
            ) else {
                return
            }
            result[application.processIdentifier] = stableID
        }

        let inspectablePIDs = applications.compactMap { application -> pid_t? in
            guard let stableID = stableIDsByPID[application.processIdentifier],
                  !app.switcherCoordinator.appIdentityLookupController.parallShortcutCandidates(
                    for: application,
                    stableID: stableID,
                    shortcuts: parallShortcuts
                  ).isEmpty else {
                return nil
            }
            return application.processIdentifier
        }
        app.switcherCoordinator.appIdentityService.retainProcessIdentityCache(
            forProcessIDs: Set(inspectablePIDs)
        )
        let processIdentityLines = DesktopCollectionsProfiler.measure("Switcher.inspectProcessIdentity", thresholdMs: 5) {
            app.switcherCoordinator.discoveryDiagnosticsController.processIdentityLines(
                forProcessIDs: inspectablePIDs,
                shortcuts: parallShortcuts
            )
        }

        let pendingRecords = applications.compactMap { application -> PendingSwitcherRunningAppRecord? in
            guard let stableID = stableIDsByPID[application.processIdentifier] else {
                return nil
            }

            var id = stableID
            var aliases = app.switcherCoordinator.appIdentityLookupController.switcherAppIdentifiers(for: application)
            var displayNameOverride: String?
            var iconPathOverride: String?

            if let shortcut = app.switcherCoordinator.appIdentityLookupController.parallShortcut(
                for: application,
                stableID: stableID,
                shortcuts: parallShortcuts,
                sanitizedIdentityLine: processIdentityLines[application.processIdentifier]
            ) {
                id = shortcut.bundleID
                aliases.formUnion(shortcut.aliases)
                displayNameOverride = shortcut.displayName
                iconPathOverride = shortcut.bundlePath
            }

            aliases.insert(id)
            aliases.insert(app.switcherCoordinator.appIdentityLookupController.switcherRuntimeIdentifier(
                for: application,
                stableID: stableID
            ))
            return PendingSwitcherRunningAppRecord(
                id: id,
                stableID: stableID,
                aliases: aliases,
                application: application,
                displayNameOverride: displayNameOverride,
                iconPathOverride: iconPathOverride
            )
        }

        let idCounts = pendingRecords.reduce(into: [String: Int]()) { result, record in
            result[record.id, default: 0] += 1
        }
        let duplicatedIDs = Set(idCounts.compactMap { id, count in
            count > 1 ? id : nil
        })

        var displayNamesByPID: [pid_t: String] = [:]
        var iconPathsByPID: [pid_t: String] = [:]
        let records = pendingRecords.map { record -> SwitcherRunningAppRecord in
            let usesRuntimeIdentifier = duplicatedIDs.contains(record.id)
            let runtimeID = app.switcherCoordinator.appIdentityLookupController.switcherRuntimeIdentifier(
                for: record.application,
                stableID: record.stableID
            )
            var aliases = record.aliases
            aliases.insert(runtimeID)
            let id = usesRuntimeIdentifier ? runtimeID : record.id

            if let displayNameOverride = record.displayNameOverride {
                displayNamesByPID[record.application.processIdentifier] = displayNameOverride
            }
            if let iconPathOverride = record.iconPathOverride {
                iconPathsByPID[record.application.processIdentifier] = iconPathOverride
            }

            return SwitcherRunningAppRecord(
                id: id,
                stableID: record.stableID,
                aliases: aliases,
                application: record.application,
                usesRuntimeIdentifier: usesRuntimeIdentifier,
                displayNameOverride: record.displayNameOverride,
                iconPathOverride: record.iconPathOverride
            )
        }

        app.switcherCoordinator.appIdentityService.setOverrides(
            displayNamesByPID: displayNamesByPID,
            iconPathsByPID: iconPathsByPID
        )
        return records
    }
}
