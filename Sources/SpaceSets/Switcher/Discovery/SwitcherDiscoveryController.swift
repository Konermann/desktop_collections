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

    init(app: AppCoordinator) {
        self.app = app
    }

    func availableSwitcherApplications(includeBlocked: Bool = false) -> [NSRunningApplication] {
        let selectedID = app.collectionsController.selectedConfiguration?.id
        return availableSwitcherCollectionModel(includeBlocked: includeBlocked).rows
            .first { $0.configuration.id == selectedID }?
            .items
            .compactMap(\.application) ?? []
    }

    func availableSwitcherCollectionModel(includeBlocked: Bool = false) -> SwitcherCollectionModel {
        let profiler = SpaceSetsProfiler(
            "Switcher.collectionRows",
            metadata: "includeBlocked=\(includeBlocked)"
        )
        var profileResult = "result=unknown"
        defer {
            profiler.end(profileResult)
        }

        let runningRecords = profiler.measure("running_records") {
            switcherRunningAppRecords(includeBlocked: includeBlocked)
        }
        profiler.measure("log_duplicates") {
            app.switcherCoordinator.discoveryDiagnosticsController.logSwitcherDuplicateAppRecords(runningRecords, context: "collection rows")
        }
        let runningItems = profiler.measure("make_model_running_items", metadata: "records=\(runningRecords.count)") {
            runningRecords.map { record in
                SwitcherModelRunningItem(
                    id: record.id,
                    aliases: record.aliases,
                    item: app.switcherCoordinator.appIdentityLookupController.switcherItem(for: record)
                )
            }
        }

        let collectionApps = app.settings.switcherCollectionApps ?? [:]
        let blockedIDs = includeBlocked ?
            Set<String>() :
            Set(app.switcherCoordinator.appIdentityLookupController.currentSwitcherBlocklist.map(\.id))
        var equivalentStoredIDCache: [String: Set<String>] = [:]

        let model = profiler.measure(
            "build_collection_rows",
            metadata: "configs=\(app.settings.configurations.count) assignedBuckets=\(collectionApps.count)"
        ) {
            SwitcherModelBuilder(
                configurations: app.settings.configurations,
                collectionApps: collectionApps,
                blockedIDs: blockedIDs,
                includeBlocked: includeBlocked,
                runningItems: runningItems,
                everywhereMode: app.switcherCoordinator.optionsController.currentEverywhereAppsDisplayMode,
                everyCollectionKey: AppCoordinator.switcherEveryCollectionKey,
                everywhereConfiguration: everywhereSwitcherConfiguration(),
                itemForStoredApp: { entry, runningItem in
                    if let runningItem {
                        return runningItem.item
                    }

                    let launchURL = self.app.switcherCoordinator.appIdentityLookupController.switcherLaunchURL(for: entry)
                    return SwitcherItem(
                        id: entry.id,
                        name: entry.name,
                        application: nil,
                        launchURL: launchURL,
                        iconPath: launchURL?.path
                    )
                },
                sortItems: { lhs, rhs in
                    self.app.switcherCoordinator.appIdentityLookupController.sortSwitcherItems(lhs, rhs)
                },
                equivalentStoredIDs: { storedID in
                    if let cachedIDs = equivalentStoredIDCache[storedID] {
                        return cachedIDs
                    }

                    let ids = self.app.switcherCoordinator.appIdentityLookupController.switcherEquivalentIdentifiers(forStoredID: storedID)
                    equivalentStoredIDCache[storedID] = ids
                    return ids
                }
            ).buildModel()
        }
        let appCount = model.rows.reduce(0) { $0 + $1.items.count }
        profileResult = "result=ok records=\(runningRecords.count) rows=\(model.rows.count) apps=\(appCount) everywhereApps=\(model.everywhereItems.count)"
        return model
    }

    func everywhereSwitcherConfiguration() -> DesktopConfiguration {
        DesktopConfiguration(
            id: AppCoordinator.switcherEverywhereRowID,
            name: "Everywhere Apps",
            assignments: [:]
        )
    }

    func runningSwitcherApplications(includeBlocked: Bool = false) -> [NSRunningApplication] {
        switcherRunningAppRecords(includeBlocked: includeBlocked).map(\.application)
    }

    func baseRunningSwitcherApplications() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { application in
            application.activationPolicy == .regular &&
                !application.isTerminated &&
                application.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }
    }

    func switcherRunningAppRecords(includeBlocked: Bool = false) -> [SwitcherRunningAppRecord] {
        let profiler = SpaceSetsProfiler(
            "Switcher.runningRecords",
            metadata: "includeBlocked=\(includeBlocked)"
        )
        var profileResult = "result=unknown"
        defer {
            profiler.end(profileResult)
        }

        let baseApplications = profiler.measure("base_applications") {
            baseRunningSwitcherApplications()
        }
        let records = profiler.measure("make_records", metadata: "baseApps=\(baseApplications.count)") {
            makeSwitcherRunningAppRecords(from: baseApplications)
        }
        guard !includeBlocked else {
            profileResult = "result=ok records=\(records.count) filtered=false"
            return records
        }

        let blockedIDs = Set(app.switcherCoordinator.appIdentityLookupController.currentSwitcherBlocklist.map(\.id))
        let filteredRecords = profiler.measure("filter_blocklist", metadata: "blockedIDs=\(blockedIDs.count)") {
            records.filter { record in
                !app.switcherCoordinator.appIdentityLookupController.switcherRecord(
                    record,
                    isAssignedBy: blockedIDs,
                    runningRecords: records
                )
            }
        }
        profileResult = "result=ok records=\(filteredRecords.count) beforeFilter=\(records.count) filtered=true"
        return filteredRecords
    }

    func makeSwitcherRunningAppRecords(from applications: [NSRunningApplication]) -> [SwitcherRunningAppRecord] {
        let profiler = SpaceSetsProfiler(
            "Switcher.makeRecords",
            metadata: "applications=\(applications.count)"
        )
        var profileResult = "result=unknown"
        defer {
            profiler.end(profileResult)
        }

        let parallShortcuts = profiler.measure("parall_shortcuts") {
            app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        }
        let stableIDsByPID = profiler.measure("stable_ids") {
            applications.reduce(into: [pid_t: String]()) { result, application in
                guard let stableID = app.switcherCoordinator.appIdentityLookupController.switcherAppIdentifier(for: application) else {
                    return
                }
                result[application.processIdentifier] = stableID
            }
        }

        let inspectablePIDs = profiler.measure("find_parall_candidate_processes", metadata: "shortcuts=\(parallShortcuts.count)") {
            applications.compactMap { application -> pid_t? in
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
        }
        app.switcherCoordinator.session.appIdentityService.retainProcessIdentityCache(
            forProcessIDs: Set(inspectablePIDs)
        )
        let processIdentityLines = profiler.measure(
            "inspect_process_identity",
            metadata: "pids=\(inspectablePIDs.count)"
        ) {
            app.switcherCoordinator.discoveryDiagnosticsController.processIdentityLines(
                forProcessIDs: inspectablePIDs,
                shortcuts: parallShortcuts
            )
        }

        let pendingRecords = profiler.measure("build_pending_records", metadata: "identityLines=\(processIdentityLines.count)") {
            applications.compactMap { application -> PendingSwitcherRunningAppRecord? in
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
                    processLine: processIdentityLines[application.processIdentifier]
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
        }

        let idCounts = pendingRecords.reduce(into: [String: Int]()) { result, record in
            result[record.id, default: 0] += 1
        }
        let duplicatedIDs = Set(idCounts.compactMap { id, count in
            count > 1 ? id : nil
        })

        var displayNamesByPID: [pid_t: String] = [:]
        var iconPathsByPID: [pid_t: String] = [:]
        let records = profiler.measure("finalize_records", metadata: "duplicates=\(duplicatedIDs.count)") {
            pendingRecords.map { record -> SwitcherRunningAppRecord in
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
        }

        app.switcherCoordinator.session.appIdentityService.setOverrides(
            displayNamesByPID: displayNamesByPID,
            iconPathsByPID: iconPathsByPID
        )
        profileResult = "result=ok records=\(records.count) parallMatches=\(displayNamesByPID.count) runtimeFallbacks=\(records.filter(\.usesRuntimeIdentifier).count)"
        return records
    }
}
