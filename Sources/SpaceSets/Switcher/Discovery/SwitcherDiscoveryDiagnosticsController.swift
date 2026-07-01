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
    spacesetsDebugLog(
        "duplicate switcher app ids context=\(context) groups=\(duplicateGroups.count) signature=\(signature)",
        category: "SwitcherDiscovery"
    )
    guard context != "collection rows" else {
        return
    }

    for stableID in duplicateGroups.keys.sorted() {
        let group = duplicateGroups[stableID] ?? []
        spacesetsDebugLog("duplicate stableID=\(stableID) count=\(group.count)", category: "SwitcherDiscovery")
        for record in group.sorted(by: { $0.application.processIdentifier < $1.application.processIdentifier }) {
            spacesetsDebugLog(switcherDiscoveryLogLine(for: record), category: "SwitcherDiscovery")
        }
    }
}

func switcherDiscoveryLogLine(for record: SwitcherRunningAppRecord) -> String {
    let application = record.application
    let aliases = record.aliases.sorted().joined(separator: " | ")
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
        "windowOwners=\(windowOwners.isEmpty ? "-" : windowOwners)",
        "command=\(processCommandLine(forProcessID: application.processIdentifier))",
        "environment=\(processEnvironmentLine(forProcessID: application.processIdentifier))",
        "aliases=\(aliases)"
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

func processCommandLine(forProcessID processID: pid_t) -> String {
    processInspectionLine(forProcessID: processID, includeEnvironment: false)
}

func processEnvironmentLine(forProcessID processID: pid_t) -> String {
    processInspectionLine(forProcessID: processID, includeEnvironment: true)
}

func processInspectionLine(forProcessID processID: pid_t, includeEnvironment: Bool) -> String {
    let lines = processInspectionLines(forProcessIDs: [processID], includeEnvironment: includeEnvironment)
    return lines[processID] ?? "-"
}

func processInspectionLines(forProcessIDs processIDs: [pid_t], includeEnvironment: Bool) -> [pid_t: String] {
    app.switcherCoordinator.session.appIdentityService.processInspectionLines(
        forProcessIDs: processIDs,
        includeEnvironment: includeEnvironment
    ) { [weak self] missingProcessIDs, includeEnvironment in
        guard let self else {
            return [:]
        }
        return self.fetchProcessInspectionLines(
            forProcessIDs: missingProcessIDs,
            includeEnvironment: includeEnvironment
        )
    }
}

func fetchProcessInspectionLines(forProcessIDs processIDs: [pid_t], includeEnvironment: Bool) -> [pid_t: String] {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/ps")
    var arguments = ["-p", processIDs.map(String.init).joined(separator: ","), "-ww"]
    if includeEnvironment {
        arguments.append("-E")
    }
    arguments.append(contentsOf: ["-o", "pid=,command="])
    process.arguments = arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = Pipe()

    do {
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            return [:]
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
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
        spacesetsDebugLog(
            "ps failed includeEnvironment=\(includeEnvironment): \(error.localizedDescription)",
            category: "SwitcherDiscovery"
        )
        return [:]
    }
}
}
