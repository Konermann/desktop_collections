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
    let runningApplications = RunningApplicationList()

    init(app: AppCoordinator) {
        self.app = app
        runningApplications.menuBarApplicationPaths = { [unowned self] in chosenApplicationPaths().programs }
    }

    func chosenApplicationPaths() -> ChosenApplicationPaths {
        let apps = app.settings.switcherCollectionApps ?? [:]
        let identityService = app.switcherCoordinator.appIdentityService
        if let known = identityService.chosenApplicationPaths, known.apps == apps {
            return known
        }
        let lookup = app.switcherCoordinator.appIdentityLookupController
        let shortcuts = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        let chosen = Set(apps.values.joined().compactMap { lookup.normalizedPath(lookup.switcherLaunchURL(for: $0)) })
        let paths = ChosenApplicationPaths(
            apps: apps,
            chosen: chosen,
            programs: Set(chosen.map { path in
                let copy = shortcuts.first { $0.bundlePath == path }
                return copy?.targetBundle.flatMap { lookup.normalizedPath($0.bundleURL) } ?? path
            })
        )
        identityService.chosenApplicationPaths = paths
        return paths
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
            let pid = record.application.facts.processID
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
                    let lhsUsage = lhs.application.flatMap { usageScoreByPID[$0.facts.processID] } ??
                        usageOrder[lhs.id] ?? 0
                    let rhsUsage = rhs.application.flatMap { usageScoreByPID[$0.facts.processID] } ??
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
        let model = model ?? availableSwitcherCollectionModel()
        let items = model.rows.flatMap(\.items) + model.everywhereItems + model.searchOnlyItems
        SwitcherIconPictures.shared.prepare(
            iconsAtPaths: items.compactMap { $0.iconPath ?? $0.launchURL?.path },
            isDark: NSApp.effectiveAppearance.isDark
        )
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
        return runningApplications.refresh() ? search(switcherRunningAppRecords(includeBlocked: true)) : nil
    }

    func switcherRunningAppRecords(includeBlocked: Bool = false) -> [SwitcherRunningAppRecord] {
        let records = makeSwitcherRunningAppRecords(from: runningApplications.current())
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
            result[application.facts.processID] = stableID
        }

        let inspectablePIDs = applications.compactMap { application -> pid_t? in
            guard let stableID = stableIDsByPID[application.facts.processID],
                  !app.switcherCoordinator.appIdentityLookupController.parallShortcutCandidates(
                    for: application,
                    stableID: stableID,
                    shortcuts: parallShortcuts
                  ).isEmpty else {
                return nil
            }
            return application.facts.processID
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

        let pendingRecords = withoutUnwantedMenuBarApps(applications.compactMap { application in
            guard let stableID = stableIDsByPID[application.facts.processID] else {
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
                sanitizedIdentityLine: processIdentityLines[application.facts.processID]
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
        })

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
                displayNamesByPID[record.application.facts.processID] = displayNameOverride
            }
            if let iconPathOverride = record.iconPathOverride {
                iconPathsByPID[record.application.facts.processID] = iconPathOverride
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

    /// Nobody notices if a menu bar app runs twice, so one of them is enough, and none if the app is also open
    /// with a Dock icon. Of an app and its copies made with Parall, only the chosen ones count.
    private func withoutUnwantedMenuBarApps(
        _ records: [PendingSwitcherRunningAppRecord]
    ) -> [PendingSwitcherRunningAppRecord] {
        guard records.contains(where: \.application.isInMenuBar) else {
            return records
        }
        let chosenPaths = chosenApplicationPaths().chosen
        var knownIDs = Set(records.filter { !$0.application.isInMenuBar }.map(\.id))
        return records.filter { record in
            !record.application.isInMenuBar ||
                chosenPaths.contains(record.iconPathOverride ?? record.stableID) && knownIDs.insert(record.id).inserted
        }
    }
}
