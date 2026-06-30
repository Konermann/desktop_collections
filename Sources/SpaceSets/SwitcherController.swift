import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

struct RenderedSwitcherRow {
    var view: NSView
    var titlePlaceholder: NSTextField
    var titleText: String
    var title: NSAttributedString
    var isCurrent: Bool
}

struct SwitcherRunningAppRecord {
    var id: String
    var stableID: String
    var aliases: Set<String>
    var application: NSRunningApplication
    var usesRuntimeIdentifier: Bool
    var displayNameOverride: String?
    var iconPathOverride: String?
}

private struct PendingSwitcherRunningAppRecord {
    var id: String
    var stableID: String
    var aliases: Set<String>
    var application: NSRunningApplication
    var displayNameOverride: String?
    var iconPathOverride: String?
}

struct SwitcherLayoutMetrics {
    var panelWidth: CGFloat
    var panelHeight: CGFloat
    var iconRowWidth: CGFloat
    var iconColumns: Int
    var currentAppearance: SwitcherRowAppearance
    var neighborAppearance: SwitcherRowAppearance
}

struct SwitcherRowAppearance {
    var itemSize: NSSize
    var imageSize: CGFloat
    var titleFont: NSFont
    var placementFontSize: CGFloat
    var placementLabelWidth: CGFloat
    var horizontalSpacing: CGFloat
    var verticalSpacing: CGFloat
    var contentSpacing: CGFloat
}

extension AppDelegate {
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
    var runningItemsByID: [String: SwitcherItem] = [:]
    profiler.measure("index_running_apps", metadata: "records=\(runningRecords.count)") {
        for record in runningRecords {
            let item = switcherItem(for: record)
            if let existingItem = runningItemsByID[record.id],
               sortSwitcherItems(existingItem, item) {
                continue
            }
            runningItemsByID[record.id] = item
        }
    }

    let collectionApps = settings.switcherCollectionApps ?? [:]
    let validCollectionIDs = Set(settings.configurations.map { $0.id.uuidString })
    let blockedIDs = includeBlocked ? Set<String>() : Set(currentSwitcherBlocklist.map(\.id))
    let shouldIncludeConfiguredApp: (SwitcherKnownApp) -> Bool = { entry in
        includeBlocked || !blockedIDs.contains(entry.id)
    }
    let sharedEntries = (collectionApps[Self.switcherEveryCollectionKey] ?? [])
        .filter(shouldIncludeConfiguredApp)
    let sharedIDs = Set(sharedEntries.map(\.id))
    let everywhereMode = currentSwitcherEverywhereAppsDisplayMode
    let globallyAssignedIDs = Set(collectionApps.flatMap { item in
        item.key == Self.switcherEveryCollectionKey || validCollectionIDs.contains(item.key) ?
            item.value.map(\.id) :
            []
    })
    let unknownRecords = runningRecords.filter { record in
        !switcherRecord(record, isAssignedBy: globallyAssignedIDs, runningRecords: runningRecords)
    }

    let rows = profiler.measure(
        "build_collection_rows",
        metadata: "configs=\(settings.configurations.count) assignedIDs=\(globallyAssignedIDs.count) unknown=\(unknownRecords.count)"
    ) {
        var builtRows: [SwitcherCollectionRow] = []

        if everywhereMode == .separateTopRow {
            var sharedItemsByKey: [String: SwitcherItem] = [:]
            for entry in sharedEntries {
                insertSwitcherItem(
                    switcherItem(
                        for: entry,
                        runningRecords: runningRecords,
                        runningItemsByID: runningItemsByID
                    ),
                    into: &sharedItemsByKey
                )
            }

            let sharedItems = Array(sharedItemsByKey.values)
                .sorted(by: sortSwitcherItems)
            if !sharedItems.isEmpty {
                builtRows.append(SwitcherCollectionRow(
                    configurationIndex: -1,
                    configuration: everywhereSwitcherConfiguration(),
                    items: sharedItems,
                    isEverywhereRow: true
                ))
            }
        }

        for (configurationIndex, configuration) in settings.configurations.enumerated() {
            let collectionEntries = (collectionApps[configuration.id.uuidString] ?? [])
                .filter { !sharedIDs.contains($0.id) }
                .filter(shouldIncludeConfiguredApp)
            let mergedSharedEntries = everywhereMode == .mergedIntoCollections ? sharedEntries : []
            let assignedEntries = collectionEntries + mergedSharedEntries
            var itemsByKey: [String: SwitcherItem] = [:]
            for entry in assignedEntries {
                insertSwitcherItem(
                    switcherItem(
                        for: entry,
                        runningRecords: runningRecords,
                        runningItemsByID: runningItemsByID
                    ),
                    into: &itemsByKey
                )
            }

            if configurationIndex == 0 {
                for record in unknownRecords {
                    insertSwitcherItem(switcherItem(for: record), into: &itemsByKey)
                }
            }

            let items = Array(itemsByKey.values)
                .sorted(by: sortSwitcherItems)

            builtRows.append(SwitcherCollectionRow(
                configurationIndex: configurationIndex,
                configuration: configuration,
                items: items
            ))
        }

        return builtRows
    }
    let appCount = rows.reduce(0) { $0 + $1.items.count }
    profileResult = "result=ok records=\(runningRecords.count) rows=\(rows.count) apps=\(appCount) unknown=\(unknownRecords.count)"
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

    switcherDisplayNameByPID = displayNamesByPID
    switcherIconPathByPID = iconPathsByPID
    profileResult = "result=ok records=\(records.count) parallMatches=\(displayNamesByPID.count) runtimeFallbacks=\(records.filter(\.usesRuntimeIdentifier).count)"
    return records
}

func sortSwitcherApplications(_ lhs: NSRunningApplication, _ rhs: NSRunningApplication) -> Bool {
    let lhsUsage = usageScore(for: lhs)
    let rhsUsage = usageScore(for: rhs)
    if lhsUsage != rhsUsage {
        return lhsUsage > rhsUsage
    }

    let lhsName = switcherAppName(for: lhs)
    let rhsName = switcherAppName(for: rhs)
    return lhsName.localizedCaseInsensitiveCompare(rhsName) == .orderedAscending
}

func sortSwitcherItems(_ lhs: SwitcherItem, _ rhs: SwitcherItem) -> Bool {
    let lhsUsage = usageScore(for: lhs)
    let rhsUsage = usageScore(for: rhs)
    if lhsUsage != rhsUsage {
        return lhsUsage > rhsUsage
    }

    if lhs.isRunning != rhs.isRunning {
        return lhs.isRunning
    }

    return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
}

func visibleSwitcherApplications(includeBlocked: Bool = false) -> [NSRunningApplication] {
    let visibleWindowPIDs = visibleApplicationProcessIDs()
    return NSWorkspace.shared.runningApplications
        .filter { application in
            application.activationPolicy == .regular &&
                !application.isTerminated &&
                application.processIdentifier != ProcessInfo.processInfo.processIdentifier &&
                visibleWindowPIDs.contains(application.processIdentifier) &&
                (includeBlocked || !isSwitcherBlocked(application))
        }
}

func switcherBlocklistCandidateApplications() -> [NSRunningApplication] {
    let blockedIDs = Set(currentSwitcherBlocklist.map(\.id))
    let records = switcherRunningAppRecords(includeBlocked: true)
    return records
        .filter { !switcherRecord($0, isAssignedBy: blockedIDs, runningRecords: records) }
        .map(\.application)
        .sorted(by: sortSwitcherApplications)
}

func isSwitcherBlocked(_ application: NSRunningApplication) -> Bool {
    let blockedIDs = Set(currentSwitcherBlocklist.map(\.id))
    let runningRecords = switcherRunningAppRecords(includeBlocked: true)
    guard let currentRecord = runningRecords.first(where: { $0.application.processIdentifier == application.processIdentifier }) else {
        return false
    }

    return switcherRecord(currentRecord, isAssignedBy: blockedIDs, runningRecords: runningRecords)
}

var currentSwitcherBlocklist: [SwitcherBlockedApp] {
    settings.switcherBlocklist ?? []
}

func switcherAppIdentifier(for application: NSRunningApplication) -> String? {
    if let bundlePath = normalizedPath(application.bundleURL),
       !bundlePath.isEmpty {
        return bundlePath
    }

    if let executablePath = application.executableURL?.path,
       !executablePath.isEmpty {
        return executablePath
    }

    if let bundleIdentifier = application.bundleIdentifier,
       !bundleIdentifier.isEmpty {
        return bundleIdentifier
    }

    return application.localizedName
}

func switcherAppIdentifiers(for application: NSRunningApplication) -> Set<String> {
    var identifiers = Set<String>()
    if let primaryIdentifier = switcherAppIdentifier(for: application) {
        identifiers.insert(primaryIdentifier)
    }
    if let bundlePath = normalizedPath(application.bundleURL) {
        identifiers.insert(bundlePath)
    }
    if let executablePath = application.executableURL?.path,
       !executablePath.isEmpty {
        identifiers.insert(executablePath)
    }
    if let bundleIdentifier = application.bundleIdentifier,
       !bundleIdentifier.isEmpty {
        identifiers.insert(bundleIdentifier)
    }
    if let name = application.localizedName,
       !name.isEmpty {
        identifiers.insert(name)
    }
    return identifiers
}

func switcherRuntimeIdentifier(for application: NSRunningApplication, stableID: String) -> String {
    "__spacesets_runtime_pid__:\(application.processIdentifier):\(stableID)"
}

func stableIDFromSwitcherRuntimeIdentifier(_ id: String) -> String? {
    let prefix = "__spacesets_runtime_pid__:"
    guard id.hasPrefix(prefix) else {
        return nil
    }

    let remainder = id.dropFirst(prefix.count)
    guard let separator = remainder.firstIndex(of: ":") else {
        return nil
    }

    let stableID = remainder[remainder.index(after: separator)...]
    return stableID.isEmpty ? nil : String(stableID)
}

func parallShortcutCandidates(
    for application: NSRunningApplication,
    stableID: String,
    shortcuts: [ParallShortcutApp]
) -> [ParallShortcutApp] {
    let executablePath = normalizedPath(application.executableURL)
    let bundleIdentifier = application.bundleIdentifier
    return shortcuts.filter { shortcut in
        if shortcut.targetBundleID == bundleIdentifier {
            return true
        }
        if let shortcutExecutablePath = shortcut.executablePath,
           shortcutExecutablePath == executablePath {
            return true
        }
        if let targetURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: shortcut.targetBundleID),
           normalizedPath(targetURL) == stableID {
            return true
        }
        return false
    }
}

func parallShortcut(
    for application: NSRunningApplication,
    stableID: String,
    shortcuts: [ParallShortcutApp],
    processLine: String?
) -> ParallShortcutApp? {
    let candidates = parallShortcutCandidates(
        for: application,
        stableID: stableID,
        shortcuts: shortcuts
    )
    guard !candidates.isEmpty,
          let processLine,
          processLine != "-" else {
        return nil
    }

    let bundleMatches = candidates.filter { shortcut in
        processLine.contains("__CFBundleIdentifier=\(shortcut.bundleID)") ||
            processLine.contains("XPC_SERVICE_NAME=application.\(shortcut.bundleID).") ||
            processLine.contains(shortcut.bundleID)
    }
    if bundleMatches.count == 1 {
        return bundleMatches[0]
    }

    let pathMatches = candidates.filter { shortcut in
        shortcutProcessMarkers(for: shortcut).contains { marker in
            processLine.contains(marker)
        }
    }
    if pathMatches.count == 1 {
        return pathMatches[0]
    }

    return nil
}

func shortcutProcessMarkers(for shortcut: ParallShortcutApp) -> [String] {
    var markers: [String] = []
    if let homeDirectory = shortcut.homeDirectory {
        markers.append(homeDirectory)
    }
    if let dataStoragePath = shortcut.dataStoragePath {
        markers.append(dataStoragePath)
    }
    if let arguments = shortcut.arguments {
        markers.append(arguments)
        markers.append(arguments.replacingOccurrences(of: "\"", with: ""))
    }
    return markers.filter { !$0.isEmpty }
}

func normalizedPath(_ url: URL?) -> String? {
    guard let path = url?.standardizedFileURL.path,
          !path.isEmpty else {
        return nil
    }
    return path
}

func switcherItem(for record: SwitcherRunningAppRecord) -> SwitcherItem {
    let name = switcherAppName(for: record)
    let knownApp = SwitcherKnownApp(id: record.id, name: name)
    let launchURL = switcherLaunchURL(for: knownApp) ??
        record.iconPathOverride.map { URL(fileURLWithPath: $0) } ??
        record.application.bundleURL
    let iconPath = record.iconPathOverride ?? launchURL?.path ?? record.application.bundleURL?.path

    return SwitcherItem(
        id: record.id,
        name: name,
        application: record.application,
        launchURL: launchURL,
        iconPath: iconPath
    )
}

func switcherItem(
    for entry: SwitcherKnownApp,
    runningRecords: [SwitcherRunningAppRecord],
    runningItemsByID: [String: SwitcherItem]
) -> SwitcherItem {
    if let record = switcherRunningRecord(
        forStoredID: entry.id,
        runningRecords: runningRecords,
        runningItemsByID: runningItemsByID
    ) {
        return switcherItem(for: record)
    }

    let launchURL = switcherLaunchURL(for: entry)
    return SwitcherItem(
        id: entry.id,
        name: entry.name,
        application: nil,
        launchURL: launchURL,
        iconPath: launchURL?.path
    )
}

func insertSwitcherItem(_ item: SwitcherItem, into itemsByKey: inout [String: SwitcherItem]) {
    let key = item.dedupeKey
    guard let existingItem = itemsByKey[key] else {
        itemsByKey[key] = item
        return
    }

    if sortSwitcherItems(item, existingItem) {
        itemsByKey[key] = item
    }
}

func switcherRunningRecord(
    forStoredID storedID: String,
    runningRecords: [SwitcherRunningAppRecord],
    runningItemsByID: [String: SwitcherItem]
) -> SwitcherRunningAppRecord? {
    if runningItemsByID[storedID] != nil {
        return runningRecords.first { $0.id == storedID }
    }

    let aliasMatches = runningRecords.filter { record in
        record.aliases.contains(storedID)
    }
    guard aliasMatches.count == 1 else {
        return nil
    }
    return aliasMatches.first
}

func switcherLaunchURL(for entry: SwitcherKnownApp) -> URL? {
    let launchID = stableIDFromSwitcherRuntimeIdentifier(entry.id) ?? entry.id
    let shortcuts = parallShortcutApps()
    if let shortcut = shortcuts.first(where: {
        $0.bundleID == entry.id ||
            $0.bundlePath == entry.id ||
            $0.aliases.contains(entry.id) ||
            $0.bundleID == launchID ||
            $0.bundlePath == launchID ||
            $0.aliases.contains(launchID)
    }) {
        return shortcut.bundleURL
    }

    if FileManager.default.fileExists(atPath: launchID) {
        return URL(fileURLWithPath: launchID).standardizedFileURL
    }

    if let bundleURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: launchID) {
        return bundleURL
    }

    let displayNameMatches = shortcuts.filter { $0.displayName == entry.name }
    if displayNameMatches.count == 1 {
        return displayNameMatches[0].bundleURL
    }

    return nil
}

func switcherApplication(
    forStoredID storedID: String,
    runningRecords: [SwitcherRunningAppRecord],
    runningAppsByID: [String: NSRunningApplication]
) -> NSRunningApplication? {
    if let application = runningAppsByID[storedID] {
        return application
    }

    let aliasMatches = runningRecords.filter { record in
        record.aliases.contains(storedID)
    }
    guard aliasMatches.count == 1 else {
        return nil
    }
    return aliasMatches.first?.application
}

func switcherRecord(
    _ record: SwitcherRunningAppRecord,
    isAssignedBy storedIDs: Set<String>,
    runningRecords: [SwitcherRunningAppRecord]
) -> Bool {
    if storedIDs.contains(record.id) {
        return true
    }

    for storedID in storedIDs {
        let aliasMatches = runningRecords.filter { candidate in
            candidate.aliases.contains(storedID)
        }
        if aliasMatches.count == 1,
           aliasMatches.first?.application.processIdentifier == record.application.processIdentifier {
            return true
        }
    }

    return false
}

func switcherAppName(for record: SwitcherRunningAppRecord) -> String {
    let name = record.displayNameOverride ?? switcherAppName(for: record.application)
    guard record.usesRuntimeIdentifier else {
        return name
    }
    return "\(name) (PID \(record.application.processIdentifier))"
}

func switcherAppName(for application: NSRunningApplication) -> String {
    if let override = switcherDisplayNameByPID[application.processIdentifier] {
        return override
    }

    return application.bundleURL?.deletingPathExtension().lastPathComponent ??
        application.localizedName ??
        application.bundleIdentifier ??
        application.executableURL?.lastPathComponent ??
        "Unknown App"
}

func switcherIcon(for application: NSRunningApplication) -> NSImage? {
    if let iconPath = switcherIconPathByPID[application.processIdentifier],
       FileManager.default.fileExists(atPath: iconPath) {
        return NSWorkspace.shared.icon(forFile: iconPath)
    }

    return application.icon
}

func switcherIcon(for item: SwitcherItem) -> NSImage? {
    if let application = item.application,
       let icon = switcherIcon(for: application) {
        return icon
    }

    if let iconPath = item.iconPath,
       FileManager.default.fileExists(atPath: iconPath) {
        return NSWorkspace.shared.icon(forFile: iconPath)
    }

    if let launchURL = item.launchURL {
        return NSWorkspace.shared.icon(forFile: launchURL.path)
    }

    if FileManager.default.fileExists(atPath: item.id) {
        return NSWorkspace.shared.icon(forFile: item.id)
    }

    return NSImage(named: NSImage.applicationIconName)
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
    guard signature != lastSwitcherDuplicateLogSignature ||
        now - lastSwitcherDuplicateLogTime > 10 else {
        return
    }

    lastSwitcherDuplicateLogSignature = signature
    lastSwitcherDuplicateLogTime = now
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
        "displayName=\(switcherAppName(for: record))",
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
        guard let ownerPID = processIDValue(window[kCGWindowOwnerPID as String]),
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
    let uniqueProcessIDs = Array(Set(processIDs)).sorted()
    guard !uniqueProcessIDs.isEmpty else {
        return [:]
    }

    let cache = includeEnvironment ? switcherProcessEnvironmentLineCache : switcherProcessCommandLineCache
    let missingProcessIDs = uniqueProcessIDs.filter { cache[$0] == nil }
    if !missingProcessIDs.isEmpty {
        let fetchedLines = fetchProcessInspectionLines(
            forProcessIDs: missingProcessIDs,
            includeEnvironment: includeEnvironment
        )
        if includeEnvironment {
            switcherProcessEnvironmentLineCache.merge(fetchedLines) { _, new in new }
        } else {
            switcherProcessCommandLineCache.merge(fetchedLines) { _, new in new }
        }
    }

    let updatedCache = includeEnvironment ? switcherProcessEnvironmentLineCache : switcherProcessCommandLineCache
    return uniqueProcessIDs.reduce(into: [pid_t: String]()) { result, processID in
        if let line = updatedCache[processID] {
            result[processID] = line
        }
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

func captureSwitcherPreviousApplication() {
    let currentApplication = NSWorkspace.shared.frontmostApplication
    if currentApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
        switcherPreviousApplication = nil
    } else {
        switcherPreviousApplication = currentApplication
    }
}

func captureSwitcherAppOrderSnapshot() {
    var applicationsByPID: [pid_t: NSRunningApplication] = [:]
    for application in NSWorkspace.shared.runningApplications {
        guard application.activationPolicy == .regular,
              !application.isTerminated,
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            continue
        }
        applicationsByPID[application.processIdentifier] = application
    }

    switcherAppOrderSnapshot = visibleApplicationProcessIDsInFrontToBackOrder()
        .compactMap { applicationsByPID[$0] }
}

func restoreSwitcherAppOrderSnapshot() {
    guard !switcherAppOrderSnapshot.isEmpty else {
        return
    }

    for application in switcherAppOrderSnapshot.reversed() where !application.isTerminated {
        application.activate(options: [])
    }
}

func visibleApplicationProcessIDsInFrontToBackOrder() -> [pid_t] {
    guard let windowInfo = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements],
        kCGNullWindowID
    ) as? [[String: Any]] else {
        return []
    }

    var seenPIDs = Set<pid_t>()
    return windowInfo.compactMap { window in
        guard let layer = intValue(window[kCGWindowLayer as String]),
              layer == 0,
              let ownerPID = processIDValue(window[kCGWindowOwnerPID as String]),
              seenPIDs.insert(ownerPID).inserted,
              let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let width = cgFloatValue(bounds["Width"]),
              let height = cgFloatValue(bounds["Height"]),
              width > 32,
              height > 32 else {
            return nil
        }

        return ownerPID
    }
}

func isSwitcherApplicationAssignedToEveryCollection(_ id: String) -> Bool {
    (settings.switcherCollectionApps?[Self.switcherEveryCollectionKey] ?? []).contains { $0.id == id }
}

@discardableResult
func addSwitcherApplication(_ entry: SwitcherKnownApp, toCollectionKey collectionKey: String) -> Bool {
    let validCollectionIDs = Set(settings.configurations.map { $0.id.uuidString })
    guard collectionKey == Self.switcherEveryCollectionKey || validCollectionIDs.contains(collectionKey) else {
        return false
    }

    var collectionApps = settings.switcherCollectionApps ?? [:]
    var knownByID: [String: SwitcherKnownApp] = [:]
    for knownApp in collectionApps[collectionKey] ?? [] {
        knownByID[knownApp.id] = knownApp
    }

    guard knownByID[entry.id] != entry else {
        return false
    }

    knownByID[entry.id] = entry
    collectionApps[collectionKey] = knownByID.values.sorted(by: sortSwitcherKnownApps)
    if collectionKey == Self.switcherEveryCollectionKey {
        for key in validCollectionIDs {
            guard var entries = collectionApps[key] else {
                continue
            }
            entries.removeAll { $0.id == entry.id }
            if entries.isEmpty {
                collectionApps.removeValue(forKey: key)
            } else {
                collectionApps[key] = entries.sorted(by: sortSwitcherKnownApps)
            }
        }
    }
    settings.switcherCollectionApps = collectionApps
    settings.switcherCollectionAppsAreManual = true
    return true
}

func removeSwitcherApplication(id: String, fromCollectionKey collectionKey: String) -> SwitcherKnownApp? {
    let validCollectionIDs = Set(settings.configurations.map { $0.id.uuidString })
    guard collectionKey == Self.switcherEveryCollectionKey || validCollectionIDs.contains(collectionKey) else {
        return nil
    }

    var collectionApps = settings.switcherCollectionApps ?? [:]
    guard var entries = collectionApps[collectionKey],
          let removedEntry = entries.first(where: { $0.id == id }) else {
        return nil
    }

    entries.removeAll { $0.id == id }
    if entries.isEmpty {
        collectionApps.removeValue(forKey: collectionKey)
    } else {
        collectionApps[collectionKey] = entries.sorted(by: sortSwitcherKnownApps)
    }
    settings.switcherCollectionApps = collectionApps.isEmpty ? nil : collectionApps
    settings.switcherCollectionAppsAreManual = true
    return removedEntry
}

func sortSwitcherKnownApps(_ lhs: SwitcherKnownApp, _ rhs: SwitcherKnownApp) -> Bool {
    lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
}

func visibleApplicationProcessIDs() -> Set<pid_t> {
    guard let windowInfo = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements],
        kCGNullWindowID
    ) as? [[String: Any]] else {
        return []
    }

    return windowInfo.reduce(into: Set<pid_t>()) { result, window in
        guard let layer = intValue(window[kCGWindowLayer as String]),
              layer == 0,
              let ownerPID = processIDValue(window[kCGWindowOwnerPID as String]),
              let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let width = cgFloatValue(bounds["Width"]),
              let height = cgFloatValue(bounds["Height"]),
              width > 32,
              height > 32 else {
            return
        }

        result.insert(ownerPID)
    }
}

func intValue(_ value: Any?) -> Int? {
    if let number = value as? NSNumber {
        return number.intValue
    }
    return value as? Int
}

func processIDValue(_ value: Any?) -> pid_t? {
    if let number = value as? NSNumber {
        return pid_t(number.int32Value)
    }
    if let int = value as? Int {
        return pid_t(int)
    }
    return nil
}

func cgFloatValue(_ value: Any?) -> CGFloat? {
    if let number = value as? NSNumber {
        return CGFloat(truncating: number)
    }
    if let double = value as? Double {
        return CGFloat(double)
    }
    if let int = value as? Int {
        return CGFloat(int)
    }
    return nil
}

func usageScore(for application: NSRunningApplication) -> TimeInterval {
    guard let key = usageKey(for: application) else {
        return 0
    }
    return appUsageOrder[key] ?? 0
}

func usageScore(for item: SwitcherItem) -> TimeInterval {
    guard let key = usageKey(for: item) else {
        return 0
    }
    return appUsageOrder[key] ?? 0
}

func usageKey(for application: NSRunningApplication) -> String? {
    switcherAppIdentifier(for: application)
}

func usageKey(for item: SwitcherItem) -> String? {
    if let application = item.application {
        return usageKey(for: application)
    }
    return item.id
}

func buildSwitcherPanelIfNeeded() {
    guard switcherPanel == nil else {
        return
    }

    let panel = SwitcherPanel(
        contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    panel.acceptsMouseMovedEvents = true
    panel.level = .floating
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.onScroll = { [weak self] event in
        self?.handleSwitcherScroll(event)
    }

    let overlayView = SwitcherOverlayView()
    overlayView.wantsLayer = true
    overlayView.layer?.backgroundColor = NSColor.clear.cgColor
    overlayView.onCancel = { [weak self] in
        self?.hideWindowSwitcher(restoreFocus: true)
    }
    overlayView.onScroll = { [weak self] event in
        self?.handleSwitcherScroll(event)
    }
    overlayView.onMouseMoved = { [weak self] event in
        self?.recordSwitcherMouseMovement(event)
    }
    panel.contentView = overlayView

    let effectView = NSVisualEffectView()
    effectView.material = .hudWindow
    effectView.blendingMode = .behindWindow
    effectView.state = .active
    effectView.wantsLayer = true
    effectView.layer?.cornerRadius = 14
    effectView.translatesAutoresizingMaskIntoConstraints = false

    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.distribution = .fill
    stack.spacing = 10
    stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
    stack.translatesAutoresizingMaskIntoConstraints = false
    effectView.addSubview(stack)

    let titleOverlayView = SwitcherPassThroughOverlayView()
    titleOverlayView.wantsLayer = true
    titleOverlayView.layer?.zPosition = 10_000
    titleOverlayView.translatesAutoresizingMaskIntoConstraints = false
    effectView.addSubview(titleOverlayView)

    overlayView.addSubview(effectView)
    overlayView.switcherContentView = effectView

    let widthConstraint = effectView.widthAnchor.constraint(equalToConstant: 560)
    let heightConstraint = effectView.heightAnchor.constraint(equalToConstant: 124)

    NSLayoutConstraint.activate([
        effectView.centerXAnchor.constraint(equalTo: overlayView.centerXAnchor),
        effectView.centerYAnchor.constraint(equalTo: overlayView.centerYAnchor),
        widthConstraint,
        heightConstraint,
        stack.centerXAnchor.constraint(equalTo: effectView.centerXAnchor),
        stack.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
        stack.leadingAnchor.constraint(greaterThanOrEqualTo: effectView.leadingAnchor, constant: 14),
        stack.trailingAnchor.constraint(lessThanOrEqualTo: effectView.trailingAnchor, constant: -14),
        stack.topAnchor.constraint(greaterThanOrEqualTo: effectView.topAnchor, constant: 14),
        stack.bottomAnchor.constraint(lessThanOrEqualTo: effectView.bottomAnchor, constant: -14),
        titleOverlayView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
        titleOverlayView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
        titleOverlayView.topAnchor.constraint(equalTo: effectView.topAnchor),
        titleOverlayView.bottomAnchor.constraint(equalTo: effectView.bottomAnchor)
    ])

    switcherPanel = panel
    switcherStack = stack
    switcherTitleOverlayView = titleOverlayView
    switcherContainerWidthConstraint = widthConstraint
    switcherContainerHeightConstraint = heightConstraint
}

func renderSwitcherItems() {
    let profiler = SpaceSetsProfiler(
        "Switcher.renderItems",
        metadata: "rows=\(switcherRows.count) selectedCollectionIndex=\(selectedSwitcherCollectionIndex) selectedItemIndex=\(selectedSwitcherIndex)"
    )
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    guard let switcherStack else {
        profileResult = "result=no_stack"
        return
    }

    profiler.measure("clear_title_overlay") {
        for subview in switcherTitleOverlayView?.subviews ?? [] {
            subview.removeFromSuperview()
        }
    }

    profiler.measure("clear_rows", metadata: "oldRows=\(switcherStack.arrangedSubviews.count)") {
        for subview in switcherStack.arrangedSubviews {
            switcherStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
    }

    var renderedRows: [RenderedSwitcherRow] = []
    let displayedRows = profiler.measure("displayed_rows") {
        displayedSwitcherRows()
    }
    let metrics = profiler.measure("layout_metrics") {
        switcherLayoutMetrics(displayedRows: displayedRows)
    }
    profiler.measure("make_rows", metadata: "displayedRows=\(displayedRows.count)") {
        for displayedRow in displayedRows {
            let renderedRow = makeSwitcherRow(
                row: displayedRow.row,
                role: displayedRow.role,
                metrics: metrics
            )
            renderedRows.append(renderedRow)
            switcherStack.addArrangedSubview(renderedRow.view)
        }
    }

    profiler.measure("title_overlays", metadata: "renderedRows=\(renderedRows.count)") {
        for renderedRow in renderedRows {
            addSwitcherTitleOverlay(for: renderedRow)
        }
    }
    let renderedAppCount = displayedRows.reduce(0) { $0 + $1.row.items.count }
    profileResult = "result=ok displayedRows=\(displayedRows.count) renderedApps=\(renderedAppCount)"
}

func displayedSwitcherRows() -> [(row: SwitcherCollectionRow, role: String)] {
    guard !switcherRows.isEmpty else {
        return []
    }

    let currentIndex = max(0, min(selectedSwitcherCollectionIndex, switcherRows.count - 1))
    let selectedRow = switcherRows[currentIndex]
    let everywhereIndex = switcherRows.firstIndex { $0.isEverywhereRow }
    let normalIndices = switcherRows.indices.filter { !switcherRows[$0].isEverywhereRow }
    var rows: [(Int, String)] = []

    if let everywhereIndex {
        rows.append((everywhereIndex, selectedRow.isEverywhereRow ? "current" : "everywhere"))
    }

    if selectedRow.isEverywhereRow {
        let fallbackIndex = validSwitcherReturnIndexFromEverywhere() ?? selectedConfigurationSwitcherRowIndex()
        if switcherRows.indices.contains(fallbackIndex),
           !switcherRows[fallbackIndex].isEverywhereRow {
            rows.append((fallbackIndex, "next"))
        }
    } else if let currentNormalPosition = normalIndices.firstIndex(of: currentIndex) {
        let normalCount = normalIndices.count
        if normalCount > 1 {
            rows.append((normalIndices[(currentNormalPosition - 1 + normalCount) % normalCount], "previous"))
        }
        rows.append((currentIndex, "current"))
        if normalCount > 1 {
            rows.append((normalIndices[(currentNormalPosition + 1) % normalCount], "next"))
        }
    } else {
        rows.append((currentIndex, "current"))
    }

    var seen = Set<UUID>()
    return rows.compactMap { rowIndex, role in
        guard switcherRows.indices.contains(rowIndex) else {
            return nil
        }
        let row = switcherRows[rowIndex]
        guard !seen.contains(row.configuration.id) else {
            return nil
        }
        seen.insert(row.configuration.id)
        return (row, role)
    }
}

func selectedConfigurationSwitcherRowIndex() -> Int {
    if let selectedID = settings.selectedConfigurationID,
       let rowIndex = switcherRows.firstIndex(where: { !$0.isEverywhereRow && $0.configuration.id == selectedID }) {
        return rowIndex
    }
    return switcherRows.firstIndex { !$0.isEverywhereRow } ?? 0
}

func selectedSwitcherRow() -> SwitcherCollectionRow? {
    guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
        return nil
    }
    return switcherRows[selectedSwitcherCollectionIndex]
}

func isSelectedSwitcherRow(_ row: SwitcherCollectionRow) -> Bool {
    guard let selectedRow = selectedSwitcherRow() else {
        return false
    }
    return selectedRow.configuration.id == row.configuration.id
}

func validSwitcherReturnIndexFromEverywhere() -> Int? {
    guard let rowIndex = returnSwitcherCollectionIndexBeforeEverywhere,
          switcherRows.indices.contains(rowIndex),
          !switcherRows[rowIndex].isEverywhereRow else {
        return nil
    }
    return rowIndex
}

func switcherRowAppearance(isCurrent: Bool, scale: CGFloat = 1) -> SwitcherRowAppearance {
    if isCurrent {
        return SwitcherRowAppearance(
            itemSize: NSSize(width: 98 * scale, height: 108 * scale),
            imageSize: 64 * scale,
            titleFont: .systemFont(ofSize: 15 * scale, weight: .semibold),
            placementFontSize: 9 * scale,
            placementLabelWidth: 88 * scale,
            horizontalSpacing: 14 * scale,
            verticalSpacing: 8 * scale,
            contentSpacing: 4 * scale
        )
    }

    return SwitcherRowAppearance(
        itemSize: NSSize(width: 56, height: 62),
        imageSize: 37,
        titleFont: .systemFont(ofSize: 12, weight: .medium),
        placementFontSize: 7,
        placementLabelWidth: 50,
        horizontalSpacing: 8,
        verticalSpacing: 5,
        contentSpacing: 2
    )
}

func switcherCollectionTitleText(for row: SwitcherCollectionRow) -> String {
    if row.isEverywhereRow {
        return row.configuration.name
    }

    let collectionNumber = row.configurationIndex + 1
    let desktopText = switcherDesktopText(for: row.configuration)
    guard !desktopText.isEmpty else {
        return "\(row.configuration.name) – \(collectionNumber)"
    }
    return "\(row.configuration.name) – \(collectionNumber) – \(desktopText)"
}

func switcherCollectionTitle(for row: SwitcherCollectionRow, appearance: SwitcherRowAppearance) -> NSAttributedString {
    if row.isEverywhereRow {
        return NSAttributedString(
            string: row.configuration.name,
            attributes: [
                .font: appearance.titleFont,
                .foregroundColor: NSColor.labelColor
            ]
        )
    }

    let collectionNumber = row.configurationIndex + 1
    let primaryText = "\(row.configuration.name) – \(collectionNumber)"
    let desktopText = switcherDesktopText(for: row.configuration)
    let title = NSMutableAttributedString(
        string: primaryText,
        attributes: [
            .font: appearance.titleFont,
            .foregroundColor: NSColor.labelColor
        ]
    )

    guard !desktopText.isEmpty else {
        return title
    }

    title.append(NSAttributedString(
        string: " – \(desktopText)",
        attributes: [
            .font: appearance.titleFont,
            .foregroundColor: NSColor.secondaryLabelColor
        ]
    ))
    return title
}

func switcherDesktopText(for configuration: DesktopConfiguration) -> String {
    let desktopNumbers = displays
        .compactMap { configuration.assignments[$0.id] }

    let orderedNumbers = desktopNumbers.isEmpty ?
        configuration.assignments.values.sorted() :
        desktopNumbers

    return orderedNumbers
        .map { "D\($0)" }
        .joined(separator: " ")
}

func switcherIconColumnCount(for width: CGFloat, appearance: SwitcherRowAppearance) -> Int {
    let effectiveWidth = max(width, appearance.itemSize.width)
    return max(1, Int((effectiveWidth + appearance.horizontalSpacing) / (appearance.itemSize.width + appearance.horizontalSpacing)))
}

func switcherIconWidth(columns: Int, appearance: SwitcherRowAppearance) -> CGFloat {
    let columnCount = max(columns, 1)
    return CGFloat(columnCount) * appearance.itemSize.width +
        CGFloat(max(columnCount - 1, 0)) * appearance.horizontalSpacing
}

func switcherIconRowWidth(itemCount: Int, maxContentWidth: CGFloat, appearance: SwitcherRowAppearance) -> CGFloat {
    let usableWidth = max(appearance.itemSize.width, maxContentWidth)
    let columns = min(max(itemCount, 1), switcherIconColumnCount(for: usableWidth, appearance: appearance))
    return switcherIconWidth(columns: columns, appearance: appearance)
}

func switcherIconFlowHeight(itemCount: Int, width: CGFloat, appearance: SwitcherRowAppearance) -> CGFloat {
    let columns = switcherIconColumnCount(for: width, appearance: appearance)
    let rows = Int(ceil(Double(max(itemCount, 1)) / Double(columns)))
    return CGFloat(rows) * appearance.itemSize.height +
        CGFloat(max(rows - 1, 0)) * appearance.verticalSpacing
}

func switcherTitleWidth(for row: SwitcherCollectionRow, appearance: SwitcherRowAppearance) -> CGFloat {
    ceil(switcherCollectionTitle(for: row, appearance: appearance).size().width)
}

func switcherCurrentRowScale(
    displayedRows: [(row: SwitcherCollectionRow, role: String)],
    maxContentWidth: CGFloat,
    maxPanelHeight: CGFloat,
    targetColumns: Int
) -> CGFloat {
    guard displayedRows.contains(where: { isSelectedSwitcherRow($0.row) }) else {
        return 1
    }

    let neighborAppearance = switcherRowAppearance(isCurrent: false)
    let safetyMargin: CGFloat = 2

    func isValidScale(_ scale: CGFloat) -> Bool {
        let currentAppearance = switcherRowAppearance(isCurrent: true, scale: scale)
        let currentIconWidth = switcherIconWidth(columns: targetColumns, appearance: currentAppearance)
        guard currentIconWidth + safetyMargin <= maxContentWidth else {
            return false
        }

        let rowContentWidths = displayedRows.map { rowInfo -> CGFloat in
            let isCurrentRow = isSelectedSwitcherRow(rowInfo.row)
            let appearance = isCurrentRow ? currentAppearance : neighborAppearance
            let iconWidth = isCurrentRow ?
                currentIconWidth :
                switcherIconRowWidth(
                    itemCount: max(rowInfo.row.items.count, 1),
                    maxContentWidth: maxContentWidth,
                    appearance: appearance
                )
            let titleWidth = min(maxContentWidth, switcherTitleWidth(for: rowInfo.row, appearance: appearance))
            return min(maxContentWidth, max(iconWidth + safetyMargin, titleWidth))
        }
        let sharedWidth = max(224, min(maxContentWidth, rowContentWidths.max() ?? 224))
        let rowsHeight = displayedRows
            .map { rowInfo -> CGFloat in
                let isCurrentRow = isSelectedSwitcherRow(rowInfo.row)
                let appearance = isCurrentRow ? currentAppearance : neighborAppearance
                return switcherRowHeight(row: rowInfo.row, width: sharedWidth, appearance: appearance)
            }
            .reduce(0, +)
        let interRowSpacing = CGFloat(max(displayedRows.count - 1, 0)) * 10
        return rowsHeight + interRowSpacing + 36 + safetyMargin <= maxPanelHeight
    }

    guard isValidScale(1) else {
        return 1
    }

    var low: CGFloat = 1
    var high: CGFloat = 2
    for _ in 0..<18 {
        let candidate = (low + high) / 2
        if isValidScale(candidate) {
            low = candidate
        } else {
            high = candidate
        }
    }
    return low
}

func switcherRowHeight(row: SwitcherCollectionRow, width: CGFloat, appearance: SwitcherRowAppearance) -> CGFloat {
    let iconHeight = switcherIconFlowHeight(
        itemCount: max(row.items.count, 1),
        width: width,
        appearance: appearance
    )
    let titleHeight = ceil(appearance.titleFont.ascender - appearance.titleFont.descender + 4)
    return titleHeight + iconHeight + 5
}

func makeSwitcherRow(row: SwitcherCollectionRow, role: String, metrics: SwitcherLayoutMetrics) -> RenderedSwitcherRow {
    return SpaceSetsProfiler.measure(
        "Switcher.makeRow",
        thresholdMs: 6,
        metadata: "role=\(role) collectionIndex=\(row.configurationIndex) apps=\(row.items.count) collection=\"\(row.configuration.name)\""
    ) {
    let isCurrentRow = isSelectedSwitcherRow(row)
    let rowIndex = switcherRows.firstIndex { $0.configuration.id == row.configuration.id } ?? row.configurationIndex

    let rowStack = NSStackView()
    rowStack.orientation = .vertical
    rowStack.alignment = .centerX
    rowStack.spacing = 5

    let appearance = isCurrentRow ? metrics.currentAppearance : metrics.neighborAppearance
    let titleText = switcherCollectionTitleText(for: row)
    let titleValue = switcherCollectionTitle(for: row, appearance: appearance)
    let title = SwitcherLabelField(labelWithString: titleText)
    title.font = appearance.titleFont
    title.textColor = .clear
    title.alignment = .center
    title.setContentHuggingPriority(.required, for: .horizontal)
    title.setContentCompressionResistancePriority(.required, for: .horizontal)
    rowStack.addArrangedSubview(title)

    let iconFlow = SwitcherIconFlowView()
    iconFlow.itemSize = appearance.itemSize
    iconFlow.horizontalSpacing = appearance.horizontalSpacing
    iconFlow.verticalSpacing = appearance.verticalSpacing
    iconFlow.preferredWidth = metrics.iconRowWidth
    iconFlow.alphaValue = isCurrentRow ? 1 : 0.36
    iconFlow.translatesAutoresizingMaskIntoConstraints = false
    iconFlow.widthAnchor.constraint(equalToConstant: metrics.iconRowWidth).isActive = true
    let iconFlowHeight = switcherIconFlowHeight(
        itemCount: max(row.items.count, 1),
        width: metrics.iconRowWidth,
        appearance: appearance
    )
    iconFlow.heightAnchor.constraint(equalToConstant: iconFlowHeight).isActive = true
    rowStack.addArrangedSubview(iconFlow)

    if row.items.isEmpty {
        let emptyLabel = NSTextField(labelWithString: "No apps")
        emptyLabel.font = .systemFont(ofSize: 11)
        emptyLabel.textColor = .tertiaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.frame = NSRect(x: 0, y: 0, width: 180, height: 24)
        iconFlow.addSubview(emptyLabel)
    } else {
        for (index, item) in row.items.enumerated() {
            let placementStatus = row.isEverywhereRow ?
                SwitcherAppPlacementStatus(
                    isMisplaced: false,
                    note: "Everywhere",
                    detail: "\(item.name) is assigned to every collection."
                ) :
                switcherPlacementStatusForRendering(
                    item: item,
                    configuration: row.configuration
                )
            iconFlow.addSubview(makeSwitcherIcon(
                item: item,
                index: index,
                rowIndex: rowIndex,
                placementStatus: placementStatus,
                appearance: appearance
            ))
        }
    }

    return RenderedSwitcherRow(
        view: rowStack,
        titlePlaceholder: title,
        titleText: titleText,
        title: titleValue,
        isCurrent: isCurrentRow
    )
    }
}

func addSwitcherTitleOverlay(for renderedRow: RenderedSwitcherRow) {
    guard let switcherTitleOverlayView else {
        return
    }

    let title = SwitcherLabelField(labelWithString: renderedRow.titleText)
    title.translatesAutoresizingMaskIntoConstraints = false
    title.attributedStringValue = renderedRow.title
    title.alignment = .center
    title.alphaValue = renderedRow.isCurrent ? 1 : 0.36
    title.wantsLayer = true
    title.layer?.zPosition = 10_001
    title.setContentHuggingPriority(.required, for: .horizontal)
    title.setContentCompressionResistancePriority(.required, for: .horizontal)
    switcherTitleOverlayView.addSubview(title)

    NSLayoutConstraint.activate([
        title.centerXAnchor.constraint(equalTo: renderedRow.titlePlaceholder.centerXAnchor),
        title.centerYAnchor.constraint(equalTo: renderedRow.titlePlaceholder.centerYAnchor),
        title.widthAnchor.constraint(lessThanOrEqualTo: switcherTitleOverlayView.widthAnchor, constant: -28)
    ])
}

func makeSwitcherIcon(
    item: SwitcherItem,
    index: Int,
    rowIndex: Int,
    placementStatus: SwitcherAppPlacementStatus,
    appearance: SwitcherRowAppearance
) -> NSView {
    let tile = SwitcherIconView()
    tile.isSelected = rowIndex == selectedSwitcherCollectionIndex && index == selectedSwitcherIndex
    tile.isMisplaced = placementStatus.isMisplaced
    tile.onClick = { [weak self] in
        guard let self,
              self.switcherRows.indices.contains(rowIndex) else {
            return
        }
        if self.selectedSwitcherCollectionIndex != rowIndex {
            self.rememberSelectedSwitcherIndexForCurrentCollection()
            self.selectedSwitcherCollectionIndex = rowIndex
            self.selectedSwitcherIndex = index
            self.refreshSelectedSwitcherItems()
        } else {
            self.selectSwitcherItem(index: index)
        }
        self.activateSwitcherItem(at: index)
    }
    tile.onHover = { [weak self] in
        guard self?.selectedSwitcherCollectionIndex == rowIndex,
              self?.shouldHonorSwitcherHover == true else {
            return
        }
        self?.selectSwitcherItem(index: index)
    }
    tile.onMouseMoved = { [weak self] event in
        self?.recordSwitcherMouseMovement(event)
        guard self?.selectedSwitcherCollectionIndex == rowIndex else {
            return
        }
        self?.selectSwitcherItem(index: index)
    }
    tile.translatesAutoresizingMaskIntoConstraints = true
    tile.toolTip = placementStatus.detail

    let content = NSStackView()
    content.orientation = .vertical
    content.alignment = .centerX
    content.spacing = appearance.contentSpacing
    content.translatesAutoresizingMaskIntoConstraints = false
    tile.addSubview(content)

    let imageView = NSImageView()
    imageView.image = switcherIcon(for: item)
    imageView.imageScaling = .scaleProportionallyUpOrDown
    imageView.widthAnchor.constraint(equalToConstant: appearance.imageSize).isActive = true
    imageView.heightAnchor.constraint(equalToConstant: appearance.imageSize).isActive = true

    content.addArrangedSubview(imageView)

    let placementLabel = NSTextField(labelWithString: placementStatus.note)
    placementLabel.font = .systemFont(ofSize: appearance.placementFontSize, weight: placementStatus.isMisplaced ? .semibold : .medium)
    placementLabel.textColor = placementStatus.isMisplaced ? .systemRed : .secondaryLabelColor
    placementLabel.alignment = .center
    placementLabel.lineBreakMode = .byTruncatingTail
    placementLabel.maximumNumberOfLines = placementStatus.isMisplaced ? 2 : 1
    placementLabel.widthAnchor.constraint(lessThanOrEqualToConstant: appearance.placementLabelWidth).isActive = true
    placementLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    content.addArrangedSubview(placementLabel)

    NSLayoutConstraint.activate([
        content.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
        content.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
    ])

    return tile
}

func showSwitcherPanel() {
    let profiler = SpaceSetsProfiler("Switcher.showPanel")
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    guard let panel = switcherPanel else {
        profileResult = "result=no_panel"
        return
    }

    let screen = profiler.measure("screen") {
        switcherScreen()
    }
    let screenFrame = screen.frame
    let metrics = profiler.measure("layout_metrics") {
        switcherLayoutMetrics(for: screen)
    }
    profiler.measure("apply_frame", metadata: "panelWidth=\(Int(metrics.panelWidth)) panelHeight=\(Int(metrics.panelHeight))") {
        switcherContainerWidthConstraint?.constant = metrics.panelWidth
        switcherContainerHeightConstraint?.constant = metrics.panelHeight
        panel.setFrame(screenFrame, display: true)
    }
    profiler.measure("layout_subtree") {
        panel.contentView?.layoutSubtreeIfNeeded()
    }
    profiler.measure("activate_app") {
        NSApp.activate(ignoringOtherApps: true)
    }
    profiler.measure("order_panel") {
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(panel.contentView)
    }
    profileResult = "result=ok screenWidth=\(Int(screenFrame.width)) screenHeight=\(Int(screenFrame.height))"
}

func switcherLayoutMetrics(for screen: NSScreen? = nil) -> SwitcherLayoutMetrics {
    switcherLayoutMetrics(for: screen, displayedRows: displayedSwitcherRows())
}

func switcherLayoutMetrics(
    for screen: NSScreen? = nil,
    displayedRows: [(row: SwitcherCollectionRow, role: String)]
) -> SwitcherLayoutMetrics {
    return SpaceSetsProfiler.measure("Switcher.layoutMetrics", thresholdMs: 2) {
    let visibleFrame = (screen ?? switcherScreen()).visibleFrame
    let maxAvailableWidth = max(280, visibleFrame.width - 80)
    let maxPanelHeight = max(170, visibleFrame.height - 80)
    let maxContentWidth = max(224, maxAvailableWidth - 56)
    let safetyMargin: CGFloat = 2
    let baseCurrentAppearance = switcherRowAppearance(isCurrent: true)
    let currentRow = displayedRows.first(where: { isSelectedSwitcherRow($0.row) })?.row
    let currentItemCount = max(currentRow?.items.count ?? 1, 1)
    let baseColumnsThatFit = switcherIconColumnCount(
        for: max(baseCurrentAppearance.itemSize.width, maxContentWidth - safetyMargin),
        appearance: baseCurrentAppearance
    )
    let targetCurrentColumns = min(currentItemCount, max(1, baseColumnsThatFit))
    let currentScale = switcherCurrentRowScale(
        displayedRows: displayedRows,
        maxContentWidth: maxContentWidth,
        maxPanelHeight: maxPanelHeight,
        targetColumns: targetCurrentColumns
    )
    let currentAppearance = switcherRowAppearance(isCurrent: true, scale: currentScale)
    let neighborAppearance = switcherRowAppearance(isCurrent: false)

    let rowContentWidths = displayedRows.map { rowInfo -> CGFloat in
        let isCurrentRow = isSelectedSwitcherRow(rowInfo.row)
        let appearance = isCurrentRow ? currentAppearance : neighborAppearance
        let iconWidth = isCurrentRow ?
            switcherIconWidth(columns: targetCurrentColumns, appearance: currentAppearance) :
            switcherIconRowWidth(
                itemCount: max(rowInfo.row.items.count, 1),
                maxContentWidth: maxContentWidth,
                appearance: appearance
            )
        let titleWidth = min(maxContentWidth, switcherTitleWidth(for: rowInfo.row, appearance: appearance))
        return min(maxContentWidth, max(iconWidth + safetyMargin, titleWidth))
    }
    let iconRowWidth = max(224, min(maxContentWidth, rowContentWidths.max() ?? 224))
    let iconColumns = switcherIconColumnCount(for: iconRowWidth, appearance: currentAppearance)
    let panelWidth = min(max(iconRowWidth + 56, 280), maxAvailableWidth)

    let rowHeights = displayedRows.map { rowInfo -> CGFloat in
        let isCurrentRow = isSelectedSwitcherRow(rowInfo.row)
        let appearance = isCurrentRow ? currentAppearance : neighborAppearance
        return switcherRowHeight(row: rowInfo.row, width: iconRowWidth, appearance: appearance)
    }
    let rowsHeight = rowHeights.reduce(0, +)
    let interRowSpacing = CGFloat(max(displayedRows.count - 1, 0)) * 10
    let panelHeight = min(max(rowsHeight + interRowSpacing + 36, 170), maxPanelHeight)

    return SwitcherLayoutMetrics(
        panelWidth: panelWidth,
        panelHeight: panelHeight,
        iconRowWidth: iconRowWidth,
        iconColumns: iconColumns,
        currentAppearance: currentAppearance,
        neighborAppearance: neighborAppearance
    )
    }
}

func switcherScreen() -> NSScreen {
    let mouseLocation = NSEvent.mouseLocation
    return NSScreen.screens.first { $0.frame.contains(mouseLocation) } ??
        NSScreen.main ??
        NSScreen.screens[0]
}

func installSwitcherKeyMonitor() {
    if let switcherKeyMonitor {
        NSEvent.removeMonitor(switcherKeyMonitor)
    }
    if let switcherFlagsMonitor {
        NSEvent.removeMonitor(switcherFlagsMonitor)
    }
    if let switcherMouseMonitor {
        NSEvent.removeMonitor(switcherMouseMonitor)
    }
    if let switcherGlobalMouseDownMonitor {
        NSEvent.removeMonitor(switcherGlobalMouseDownMonitor)
    }
    if let switcherResignActiveObserver {
        NotificationCenter.default.removeObserver(switcherResignActiveObserver)
    }

    switcherKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        self?.handleSwitcherKey(event) == true ? nil : event
    }
    switcherFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
        self?.handleSwitcherModifierFlags(event)
        return nil
    }
    switcherMouseMonitor = NSEvent.addLocalMonitorForEvents(
        matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
    ) { [weak self] event in
        self?.recordSwitcherMouseMovement(event)
        return event
    }
    switcherGlobalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(
        matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    ) { [weak self] _ in
        DispatchQueue.main.async {
            self?.hideWindowSwitcher(restoreFocus: false)
        }
    }
    switcherResignActiveObserver = NotificationCenter.default.addObserver(
        forName: NSApplication.didResignActiveNotification,
        object: NSApp,
        queue: .main
    ) { [weak self] _ in
        guard self?.isSwitcherPreviewActivation != true else {
            return
        }
        self?.hideWindowSwitcher(restoreFocus: false)
    }
}

func recordSwitcherMouseMovement(_ event: NSEvent) {
    guard switcherPanel?.isVisible == true else {
        return
    }
    lastSwitcherMouseMovementTime = event.timestamp
}

var shouldHonorSwitcherHover: Bool {
    guard switcherPanel?.isVisible == true else {
        return false
    }
    return ProcessInfo.processInfo.systemUptime - lastSwitcherMouseMovementTime < 0.35
}

func resetSwitcherModifierStateFromCurrentFlags() {
    let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
    wasSwitcherCommandModifierDown = flags.contains(.command)
    wasSwitcherOptionModifierDown = flags.contains(.option)
}

func handleSwitcherModifierFlags(_ event: NSEvent) {
    guard switcherPanel?.isVisible == true else {
        return
    }

    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    let commandDown = flags.contains(.command)
    let optionDown = flags.contains(.option)

    if commandDown && !wasSwitcherCommandModifierDown {
        _ = selectEverywhereSwitcherRow()
    }
    if optionDown && !wasSwitcherOptionModifierDown {
        _ = returnToSwitcherCollectionRowFromEverywhere()
    }

    wasSwitcherCommandModifierDown = commandDown
    wasSwitcherOptionModifierDown = optionDown
}

func handleSwitcherKey(_ event: NSEvent) -> Bool {
    guard switcherPanel?.isVisible == true else {
        return false
    }

    if currentWindowSwitcherShortcut.matches(event),
       ProcessInfo.processInfo.systemUptime < suppressSwitcherShortcutKeyUntil {
        return true
    }

    if let number = switcherNumberSelection(for: event) {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command),
           !selectEverywhereSwitcherRow(),
           selectedSwitcherRow()?.isEverywhereRow != true {
            return true
        }
        selectSwitcherItem(number: number)
        return true
    }

    switch event.keyCode {
    case 36, 76:
        activateSelectedSwitcherItem()
        return true
    case 48:
        selectSwitcherItem(offset: event.modifierFlags.contains(.shift) ? -1 : 1)
        return true
    case 124:
        selectSwitcherItem(offset: 1)
        return true
    case 123:
        selectSwitcherItem(offset: -1)
        return true
    case 125:
        selectSwitcherCollection(offset: 1)
        return true
    case 126:
        selectSwitcherCollection(offset: -1)
        return true
    case 53:
        hideWindowSwitcher(restoreFocus: true)
        return true
    default:
        return true
    }
}

func switcherNumberSelection(for event: NSEvent) -> Int? {
    switch event.keyCode {
    case 18, 83:
        return 1
    case 19, 84:
        return 2
    case 20, 85:
        return 3
    case 21, 86:
        return 4
    case 23, 87:
        return 5
    case 22, 88:
        return 6
    case 26, 89:
        return 7
    case 28, 91:
        return 8
    case 25, 92:
        return 9
    case 29, 82:
        return 10
    default:
        return nil
    }
}

func handleSwitcherScroll(_ event: NSEvent) {
    guard switcherPanel?.isVisible == true else {
        return
    }

    let dominantDelta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : -event.scrollingDeltaY
    guard dominantDelta != 0 else {
        return
    }

    selectSwitcherItem(offset: dominantDelta > 0 ? 1 : -1)
}

func selectSwitcherItem(offset: Int) {
    guard !switcherItems.isEmpty else {
        return
    }

    selectedSwitcherIndex = (selectedSwitcherIndex + offset + switcherItems.count) % switcherItems.count
    rememberSelectedSwitcherIndexForCurrentCollection()
    refreshSelectedSwitcherItems()
    renderSwitcherItems()
    previewSelectedSwitcherItem()
}

func selectSwitcherItem(index: Int) {
    guard switcherItems.indices.contains(index),
          selectedSwitcherIndex != index else {
        return
    }

    selectedSwitcherIndex = index
    rememberSelectedSwitcherIndexForCurrentCollection()
    refreshSelectedSwitcherItems()
    renderSwitcherItems()
    previewSelectedSwitcherItem()
}

func selectSwitcherItem(number: Int) {
    selectSwitcherItem(index: number - 1)
}

func selectSwitcherCollection(offset: Int) {
    let navigableIndices = switcherRows.indices.filter { !switcherRows[$0].isEverywhereRow }
    guard !navigableIndices.isEmpty else {
        return
    }

    let currentIndex = switcherRows.indices.contains(selectedSwitcherCollectionIndex) ?
        selectedSwitcherCollectionIndex :
        selectedConfigurationSwitcherRowIndex()
    let baseIndex = switcherRows[currentIndex].isEverywhereRow ?
        (validSwitcherReturnIndexFromEverywhere() ?? selectedConfigurationSwitcherRowIndex()) :
        currentIndex
    let currentPosition = navigableIndices.firstIndex(of: baseIndex) ?? 0
    let nextPosition = (currentPosition + offset + navigableIndices.count) % navigableIndices.count
    selectSwitcherCollection(at: navigableIndices[nextPosition])
}

func selectSwitcherCollection(at rowIndex: Int) {
    guard switcherRows.indices.contains(rowIndex) else {
        return
    }

    rememberSelectedSwitcherIndexForCurrentCollection()
    let previousSelectedIndex = selectedSwitcherIndex
    selectedSwitcherCollectionIndex = rowIndex
    if !switcherRows[rowIndex].isEverywhereRow {
        returnSwitcherCollectionIndexBeforeEverywhere = nil
    }
    selectedSwitcherIndex = restoredSwitcherIndex(
        forCollectionAt: selectedSwitcherCollectionIndex,
        fallback: previousSelectedIndex
    )
    refreshSelectedSwitcherItems()
    if shouldApplySwitcherCollectionWhileBrowsing {
        _ = applySwitcherCollectionIfNeeded(at: selectedSwitcherCollectionIndex)
    }
    guard switcherPanel?.isVisible == true else {
        return
    }

    refreshSelectedSwitcherItems()
    renderSwitcherItems()
    showSwitcherPanel()
    refocusSwitcherPanel()
    previewSelectedSwitcherItem()
}

@discardableResult
func selectEverywhereSwitcherRow() -> Bool {
    guard let everywhereIndex = switcherRows.firstIndex(where: { $0.isEverywhereRow }) else {
        return false
    }

    if selectedSwitcherCollectionIndex != everywhereIndex {
        if switcherRows.indices.contains(selectedSwitcherCollectionIndex),
           !switcherRows[selectedSwitcherCollectionIndex].isEverywhereRow {
            returnSwitcherCollectionIndexBeforeEverywhere = selectedSwitcherCollectionIndex
        }
        selectSwitcherCollection(at: everywhereIndex)
    }
    return true
}

@discardableResult
func returnToSwitcherCollectionRowFromEverywhere() -> Bool {
    guard selectedSwitcherRow()?.isEverywhereRow == true else {
        return false
    }

    let targetIndex = validSwitcherReturnIndexFromEverywhere() ?? selectedConfigurationSwitcherRowIndex()
    guard switcherRows.indices.contains(targetIndex),
          !switcherRows[targetIndex].isEverywhereRow else {
        return false
    }

    selectSwitcherCollection(at: targetIndex)
    return true
}

func rememberSelectedSwitcherIndexForCurrentCollection() {
    guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
        return
    }
    let configurationID = switcherRows[selectedSwitcherCollectionIndex].configuration.id
    switcherSelectedIndexByCollectionID[configurationID] = selectedSwitcherIndex
}

func restoredSwitcherIndex(forCollectionAt collectionIndex: Int, fallback: Int) -> Int {
    guard switcherRows.indices.contains(collectionIndex) else {
        return 0
    }
    let row = switcherRows[collectionIndex]
    let restoredIndex = switcherSelectedIndexByCollectionID[row.configuration.id] ?? fallback
    return min(restoredIndex, max(row.items.count - 1, 0))
}

func refreshSelectedSwitcherItems() {
    guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
        switcherItems = []
        selectedSwitcherIndex = 0
        return
    }

    switcherItems = switcherRows[selectedSwitcherCollectionIndex].items
    if switcherItems.isEmpty {
        selectedSwitcherIndex = 0
    } else {
        selectedSwitcherIndex = min(selectedSwitcherIndex, switcherItems.count - 1)
    }
}

func selectedSwitcherItem() -> SwitcherItem? {
    guard switcherItems.indices.contains(selectedSwitcherIndex) else {
        return nil
    }
    return switcherItems[selectedSwitcherIndex]
}

var selectedSwitcherRowIsActiveCollection: Bool {
    guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
        return false
    }

    let row = switcherRows[selectedSwitcherCollectionIndex]
    guard !row.isEverywhereRow else {
        return false
    }
    return row.configuration.id == settings.selectedConfigurationID
}

func previewSelectedSwitcherItem() {
    guard isSwitcherAutoHighlightEnabled else {
        switcherPreviewedApplication = nil
        return
    }

    guard selectedSwitcherRowIsActiveCollection else {
        return
    }

    guard let selectedItem = selectedSwitcherItem(),
          let application = selectedItem.application else {
        return
    }
    guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
        return
    }

    if switcherPreviewedApplication?.processIdentifier == application.processIdentifier {
        return
    }

    let placementStatus = switcherPlacementStatus(
        for: application,
        configuration: switcherRows[selectedSwitcherCollectionIndex].configuration
    )
    guard !placementStatus.isMisplaced else {
        switcherPreviewedApplication = nil
        return
    }

    switcherPreviewedApplication = application
    isSwitcherPreviewActivation = true
    guard activateApplicationForSwitcher(application) else {
        isSwitcherPreviewActivation = false
        switcherPreviewedApplication = nil
        return
    }
    refocusSwitcherPanel()
    isSwitcherPreviewActivation = false
}

func refocusSwitcherPanel() {
    guard let panel = switcherPanel,
          panel.isVisible else {
        return
    }

    NSApp.activate(ignoringOtherApps: true)
    panel.orderFrontRegardless()
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(panel.contentView)
}

func activateSelectedSwitcherItem() {
    guard switcherItems.indices.contains(selectedSwitcherIndex) else {
        hideWindowSwitcher(restoreFocus: true)
        return
    }

    activateSwitcherItem(at: selectedSwitcherIndex)
}

func activateSwitcherItem(at index: Int) {
    guard switcherItems.indices.contains(index) else {
        hideWindowSwitcher(restoreFocus: true)
        return
    }

    selectedSwitcherIndex = index
    let item = switcherItems[selectedSwitcherIndex]
    let collectionIndex = selectedSwitcherCollectionIndex
    hideWindowSwitcher(restoreFocus: false)
    let didApplyCollection = applySwitcherCollectionIfNeeded(at: collectionIndex)
    let activate = { [weak self, item] in
        guard let self else {
            return
        }
        if self.activateSwitcherItem(item, updateStatusOnFailure: true) {
            self.markSwitcherItemUsed(item)
        }
    }
    if didApplyCollection {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: activate)
    } else {
        activate()
    }
}

func applySwitcherCollectionIfNeeded(at index: Int) -> Bool {
    guard switcherRows.indices.contains(index) else {
        return false
    }

    let row = switcherRows[index]
    guard !row.isEverywhereRow else {
        return false
    }
    guard settings.configurations.indices.contains(row.configurationIndex) else {
        return false
    }

    let configuration = settings.configurations[row.configurationIndex]
    guard settings.selectedConfigurationID != configuration.id else {
        return false
    }

    settings.selectedConfigurationID = configuration.id
    store.save(settings)
    refreshAll()
    apply(configuration: configuration)
    return true
}

@discardableResult
func activateSwitcherItem(_ item: SwitcherItem, updateStatusOnFailure: Bool = false) -> Bool {
    if let application = item.application {
        if shouldReopenRunningAppsWithoutWindows,
           !switcherApplicationHasVisibleNormalWindow(application),
           item.launchURL != nil {
            spacesetsDebugLog(
                "reopening running app without visible windows name=\(item.name) pid=\(application.processIdentifier)",
                category: "Switcher"
            )
            if openSwitcherItem(item, updateStatusOnFailure: false) {
                return true
            }
        }

        return activateApplicationForSwitcher(application, updateStatusOnFailure: updateStatusOnFailure)
    }

    return openSwitcherItem(item, updateStatusOnFailure: updateStatusOnFailure)
}

@discardableResult
func openSwitcherItem(_ item: SwitcherItem, updateStatusOnFailure: Bool = false) -> Bool {
    guard let launchURL = item.launchURL else {
        if updateStatusOnFailure {
            setStatus("Could not find \(item.name) to launch.", isError: true)
        }
        return false
    }

    if launchURL.pathExtension == "app" {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: launchURL, configuration: configuration) { [weak self, item] application, error in
            DispatchQueue.main.async {
                if let application {
                    self?.markApplicationUsed(application)
                    self?.markSwitcherItemUsed(item)
                } else if let error {
                    self?.setStatus("Could not launch \(item.name): \(error.localizedDescription)", isError: true)
                }
            }
        }
        return true
    }

    let opened = NSWorkspace.shared.open(launchURL)
    if !opened && updateStatusOnFailure {
        setStatus("Could not launch \(item.name).", isError: true)
    }
    return opened
}

func switcherApplicationHasVisibleNormalWindow(_ application: NSRunningApplication) -> Bool {
    guard let windowInfo = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements],
        kCGNullWindowID
    ) as? [[String: Any]] else {
        return true
    }

    return windowInfo.contains { window in
        guard let ownerPID = processIDValue(window[kCGWindowOwnerPID as String]),
              ownerPID == application.processIdentifier,
              let layer = intValue(window[kCGWindowLayer as String]),
              layer == 0,
              let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let width = cgFloatValue(bounds["Width"]),
              let height = cgFloatValue(bounds["Height"]),
              width > 32,
              height > 32 else {
            return false
        }
        return true
    }
}

func markApplicationUsed(_ application: NSRunningApplication) {
    guard let key = usageKey(for: application) else {
        return
    }
    appUsageOrder[key] = Date().timeIntervalSinceReferenceDate
}

func markSwitcherItemUsed(_ item: SwitcherItem) {
    if let application = item.application {
        markApplicationUsed(application)
    }

    guard let key = usageKey(for: item) else {
        return
    }
    appUsageOrder[key] = Date().timeIntervalSinceReferenceDate
}

func hideWindowSwitcher(restoreFocus: Bool = true) {
    switcherPanel?.orderOut(nil)
    isSwitcherPreviewActivation = false
    switcherPreviewedApplication = nil
    if let switcherKeyMonitor {
        NSEvent.removeMonitor(switcherKeyMonitor)
        self.switcherKeyMonitor = nil
    }
    if let switcherFlagsMonitor {
        NSEvent.removeMonitor(switcherFlagsMonitor)
        self.switcherFlagsMonitor = nil
    }
    if let switcherMouseMonitor {
        NSEvent.removeMonitor(switcherMouseMonitor)
        self.switcherMouseMonitor = nil
    }
    if let switcherGlobalMouseDownMonitor {
        NSEvent.removeMonitor(switcherGlobalMouseDownMonitor)
        self.switcherGlobalMouseDownMonitor = nil
    }
    if let switcherResignActiveObserver {
        NotificationCenter.default.removeObserver(switcherResignActiveObserver)
        self.switcherResignActiveObserver = nil
    }

    if restoreFocus {
        restoreSwitcherAppOrderSnapshot()
        if let switcherPreviousApplication,
           !switcherPreviousApplication.isTerminated {
            switcherPreviousApplication.activate(options: [])
        }
    }

    switcherPreviousApplication = nil
    switcherAppOrderSnapshot.removeAll()
    returnSwitcherCollectionIndexBeforeEverywhere = nil
    wasSwitcherCommandModifierDown = false
    wasSwitcherOptionModifierDown = false
}

}
