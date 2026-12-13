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
            fetchMissing: fetchProcessEnvironmentLines(forProcessIDs:),
            sanitizeFetchedLine: { line in
                shortcutMarkers.compactMap { shortcut in
                    shortcut.markers.contains(where: line.contains) ? shortcut.bundleID : nil
                }.joined(separator: " ")
            }
        )
    }

    private func fetchProcessEnvironmentLines(forProcessIDs processIDs: [pid_t]) -> [pid_t: String] {
        guard !processIDs.isEmpty else {
            return [:]
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = [
            "-p", processIDs.map(String.init).joined(separator: ","),
            "-ww", "-E", "-o", "pid=,command="
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                return [:]
            }
            let output = String(data: data, encoding: .utf8) ?? ""
            return output
                .split(separator: "\n", omittingEmptySubsequences: true)
                .reduce(into: [pid_t: String]()) { result, rawLine in
                    let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
                    let pieces = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
                    guard pieces.count == 2,
                          let processID = Int32(pieces[0]) else {
                        return
                    }

                    result[processID] = String(pieces[1])
                }
        } catch {
            desktopCollectionsDebugLog("ps environment inspection failed: \(error.localizedDescription)", category: "SwitcherDiscovery")
            return [:]
        }
    }
}
