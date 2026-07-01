import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppCoordinator {
private struct PendingSwitcherRunningAppRecord {
    var id: String
    var stableID: String
    var aliases: Set<String>
    var application: NSRunningApplication
    var displayNameOverride: String?
    var iconPathOverride: String?
}

func availableSwitcherApplications(includeBlocked: Bool = false) -> [NSRunningApplication] {
    let selectedID = selectedConfiguration?.id
    return availableSwitcherCollectionRows(includeBlocked: includeBlocked)
        .first { $0.configuration.id == selectedID }?
        .items
        .compactMap(\.application) ?? []
}

func availableSwitcherCollectionRows(includeBlocked: Bool = false) -> [SwitcherCollectionRow] {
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
        logSwitcherDuplicateAppRecords(runningRecords, context: "collection rows")
    }
    let runningItems = profiler.measure("make_model_running_items", metadata: "records=\(runningRecords.count)") {
        runningRecords.map { record in
            SwitcherModelRunningItem(
                id: record.id,
                aliases: record.aliases,
                item: switcherItem(for: record)
            )
        }
    }

    let collectionApps = settings.switcherCollectionApps ?? [:]
    let blockedIDs = includeBlocked ? Set<String>() : Set(currentSwitcherBlocklist.map(\.id))

    let rows = profiler.measure(
        "build_collection_rows",
        metadata: "configs=\(settings.configurations.count) assignedBuckets=\(collectionApps.count)"
    ) {
        SwitcherModelBuilder(
            configurations: settings.configurations,
            collectionApps: collectionApps,
            blockedIDs: blockedIDs,
            includeBlocked: includeBlocked,
            runningItems: runningItems,
            everywhereMode: currentSwitcherEverywhereAppsDisplayMode,
            everyCollectionKey: Self.switcherEveryCollectionKey,
            everywhereConfiguration: everywhereSwitcherConfiguration(),
            itemForStoredApp: { entry, runningItem in
                if let runningItem {
                    return runningItem.item
                }

                let launchURL = self.switcherLaunchURL(for: entry)
                return SwitcherItem(
                    id: entry.id,
                    name: entry.name,
                    application: nil,
                    launchURL: launchURL,
                    iconPath: launchURL?.path
                )
            },
            sortItems: { lhs, rhs in
                self.sortSwitcherItems(lhs, rhs)
            }
        ).buildRows()
    }
    let appCount = rows.reduce(0) { $0 + $1.items.count }
    profileResult = "result=ok records=\(runningRecords.count) rows=\(rows.count) apps=\(appCount)"
    return rows
}

func everywhereSwitcherConfiguration() -> DesktopConfiguration {
    DesktopConfiguration(
        id: Self.switcherEverywhereRowID,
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

    let blockedIDs = Set(currentSwitcherBlocklist.map(\.id))
    let filteredRecords = profiler.measure("filter_blocklist", metadata: "blockedIDs=\(blockedIDs.count)") {
        records.filter { record in
            !switcherRecord(record, isAssignedBy: blockedIDs, runningRecords: records)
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
        parallShortcutApps()
    }
    let stableIDsByPID = profiler.measure("stable_ids") {
        applications.reduce(into: [pid_t: String]()) { result, application in
            guard let stableID = switcherAppIdentifier(for: application) else {
                return
            }
            result[application.processIdentifier] = stableID
        }
    }

    let inspectablePIDs = profiler.measure("find_parall_candidate_processes", metadata: "shortcuts=\(parallShortcuts.count)") {
        applications.compactMap { application -> pid_t? in
            guard let stableID = stableIDsByPID[application.processIdentifier],
                  !parallShortcutCandidates(
                    for: application,
                    stableID: stableID,
                    shortcuts: parallShortcuts
                  ).isEmpty else {
                return nil
            }
            return application.processIdentifier
        }
    }
    let processEnvironmentLines = profiler.measure(
        "inspect_process_environment",
        metadata: "pids=\(inspectablePIDs.count)"
    ) {
        processInspectionLines(
            forProcessIDs: inspectablePIDs,
            includeEnvironment: true
        )
    }

    let pendingRecords = profiler.measure("build_pending_records", metadata: "envLines=\(processEnvironmentLines.count)") {
        applications.compactMap { application -> PendingSwitcherRunningAppRecord? in
            guard let stableID = stableIDsByPID[application.processIdentifier] else {
                return nil
            }

            var id = stableID
            var aliases = switcherAppIdentifiers(for: application)
            var displayNameOverride: String?
            var iconPathOverride: String?

            if let shortcut = parallShortcut(
                for: application,
                stableID: stableID,
                shortcuts: parallShortcuts,
                processLine: processEnvironmentLines[application.processIdentifier]
            ) {
                id = shortcut.bundleID
                aliases.formUnion(shortcut.aliases)
                displayNameOverride = shortcut.displayName
                iconPathOverride = shortcut.bundlePath
            }

            aliases.insert(id)
            aliases.insert(switcherRuntimeIdentifier(for: application, stableID: stableID))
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
            let runtimeID = switcherRuntimeIdentifier(for: record.application, stableID: record.stableID)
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

    switcherSession.appIdentityService.setOverrides(
        displayNamesByPID: displayNamesByPID,
        iconPathsByPID: iconPathsByPID
    )
    profileResult = "result=ok records=\(records.count) parallMatches=\(displayNamesByPID.count) runtimeFallbacks=\(records.filter(\.usesRuntimeIdentifier).count)"
    return records
}
}
