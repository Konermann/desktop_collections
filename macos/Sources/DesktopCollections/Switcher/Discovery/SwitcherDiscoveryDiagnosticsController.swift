import AppKit
import CoreGraphics
import Foundation

final class SwitcherDiscoveryDiagnosticsController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func logSwitcherDuplicateAppRecords(_ records: [SwitcherRunningAppRecord], context: String) {
        let duplicateGroups = Dictionary(grouping: records, by: \.stableID)
            .filter { $0.value.count > 1 }
        guard !duplicateGroups.isEmpty else {
            return
        }

        let signature = duplicateGroups
            .sorted { $0.key < $1.key }
            .map { stableID, records in
                let pids = records.map { String($0.application.processIdentifier) }.sorted().joined(separator: ",")
                return "\(stableID)=\(pids)"
            }
            .joined(separator: ";")
        let now = Date().timeIntervalSinceReferenceDate
        guard signature != app.switcherCoordinator.lastDuplicateLogSignature ||
            now - app.switcherCoordinator.lastDuplicateLogTime > 10 else {
            return
        }

        app.switcherCoordinator.lastDuplicateLogSignature = signature
        app.switcherCoordinator.lastDuplicateLogTime = now
        desktopCollectionsDebugLog(
            "duplicate switcher app ids context=\(context) groups=\(duplicateGroups.count) signature=\(signature)",
            category: "SwitcherDiscovery"
        )
        guard context != "collection rows" else {
            return
        }

        for stableID in duplicateGroups.keys.sorted() {
            let group = duplicateGroups[stableID] ?? []
            desktopCollectionsDebugLog("duplicate stableID=\(stableID) count=\(group.count)", category: "SwitcherDiscovery")
            for record in group.sorted(by: { $0.application.processIdentifier < $1.application.processIdentifier }) {
                desktopCollectionsDebugLog(switcherDiscoveryLogLine(for: record), category: "SwitcherDiscovery")
            }
        }
    }

    func switcherDiscoveryLogLine(for record: SwitcherRunningAppRecord) -> String {
        let application = record.application
        let windowOwners = visibleWindowOwnerNames(forProcessID: application.processIdentifier).joined(separator: " | ")
        return [
            "pid=\(application.processIdentifier)",
            "recordID=\(record.id)",
            "stableID=\(record.stableID)",
            "runtimeID=\(record.usesRuntimeIdentifier)",
            "displayName=\(app.switcherCoordinator.appIdentityLookupController.switcherAppName(for: record))",
            "localizedName=\(application.localizedName ?? "-")",
            "bundleID=\(application.bundleIdentifier ?? "-")",
            "bundleURL=\(application.bundleURL?.path ?? "-")",
            "executableURL=\(application.executableURL?.path ?? "-")",
            "iconPathOverride=\(record.iconPathOverride ?? "-")",
            "windowOwners=\(windowOwners.isEmpty ? "-" : windowOwners)"
        ].joined(separator: " ")
    }

    func visibleWindowOwnerNames(forProcessID processID: pid_t) -> [String] {
        guard let windowInfo = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var seenNames = Set<String>()
        return windowInfo.compactMap { window in
            guard let ownerPID = SwitcherActivationService.processIDValue(window[kCGWindowOwnerPID as String]),
                  ownerPID == processID,
                  let ownerName = window[kCGWindowOwnerName as String] as? String,
                  !ownerName.isEmpty,
                  seenNames.insert(ownerName).inserted else {
                return nil
            }
            return ownerName
        }
    }

    func processIdentityLines(
        forProcessIDs processIDs: [pid_t],
        shortcuts: [ParallShortcutApp]
    ) -> [pid_t: String] {
        let shortcutMarkers = shortcuts.map { shortcut in
            (
                bundleID: shortcut.bundleID,
                markers: [
                    "__CFBundleIdentifier=\(shortcut.bundleID)",
                    "XPC_SERVICE_NAME=application.\(shortcut.bundleID).",
                    shortcut.bundleID
                ] + app.switcherCoordinator.appIdentityLookupController.shortcutProcessMarkers(for: shortcut)
            )
        }

        return app.switcherCoordinator.appIdentityService.processIdentityLines(
            forProcessIDs: processIDs,
            fetchMissing: { processIDs in
                Dictionary(uniqueKeysWithValues: processIDs.compactMap { processID in
                    ProcessArguments(processID: processID).map { (processID, $0.line) }
                })
            },
            sanitizeFetchedLine: { line in
                shortcutMarkers.compactMap { shortcut in
                    shortcut.markers.contains(where: line.contains) ? shortcut.bundleID : nil
                }.joined(separator: " ")
            }
        )
    }
}
