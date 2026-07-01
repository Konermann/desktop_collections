import AppKit
import Foundation

final class SwitcherAppIdentityLookupController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func sortSwitcherApplications(_ lhs: NSRunningApplication, _ rhs: NSRunningApplication) -> Bool {
        let lhsUsage = app.switcherCoordinator.stateController.usageScore(for: lhs)
        let rhsUsage = app.switcherCoordinator.stateController.usageScore(for: rhs)
        if lhsUsage != rhsUsage {
            return lhsUsage > rhsUsage
        }

        let lhsName = switcherAppName(for: lhs)
        let rhsName = switcherAppName(for: rhs)
        return lhsName.localizedCaseInsensitiveCompare(rhsName) == .orderedAscending
    }

    func sortSwitcherItems(_ lhs: SwitcherItem, _ rhs: SwitcherItem) -> Bool {
        let lhsUsage = app.switcherCoordinator.stateController.usageScore(for: lhs)
        let rhsUsage = app.switcherCoordinator.stateController.usageScore(for: rhs)
        if lhsUsage != rhsUsage {
            return lhsUsage > rhsUsage
        }

        if lhs.isRunning != rhs.isRunning {
            return lhs.isRunning
        }

        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }

    func visibleSwitcherApplications(includeBlocked: Bool = false) -> [NSRunningApplication] {
        let visibleWindowPIDs = app.switcherCoordinator.stateController.visibleApplicationProcessIDs()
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
        let records = app.switcherCoordinator.discoveryController.switcherRunningAppRecords(includeBlocked: true)
        return records
            .filter { !switcherRecord($0, isAssignedBy: blockedIDs, runningRecords: records) }
            .map(\.application)
            .sorted(by: sortSwitcherApplications)
    }

    func isSwitcherBlocked(_ application: NSRunningApplication) -> Bool {
        let blockedIDs = Set(currentSwitcherBlocklist.map(\.id))
        let runningRecords = app.switcherCoordinator.discoveryController.switcherRunningAppRecords(includeBlocked: true)
        guard let currentRecord = runningRecords.first(where: { $0.application.processIdentifier == application.processIdentifier }) else {
            return false
        }

        return switcherRecord(currentRecord, isAssignedBy: blockedIDs, runningRecords: runningRecords)
    }

    var currentSwitcherBlocklist: [SwitcherBlockedApp] {
        app.settings.switcherBlocklist ?? []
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

    func switcherLaunchURL(for entry: SwitcherKnownApp) -> URL? {
        let launchID = stableIDFromSwitcherRuntimeIdentifier(entry.id) ?? entry.id
        let shortcuts = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        let shortcutIDs = Set([entry.id, launchID])
        if let shortcut = shortcuts.first(where: { $0.bundleID == entry.id || $0.bundlePath == entry.id }) ??
            shortcuts.first(where: { $0.bundleID == launchID || $0.bundlePath == launchID }) {
            return shortcut.bundleURL
        }

        let aliasMatches = shortcuts.filter { $0.matches(anyOf: shortcutIDs) }
        if aliasMatches.count == 1,
           let shortcut = aliasMatches.first {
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

    func switcherEquivalentIdentifiers(forStoredID storedID: String) -> Set<String> {
        let launchID = stableIDFromSwitcherRuntimeIdentifier(storedID) ?? storedID
        var identifiers = Set([storedID, launchID])

        let shortcuts = app.switcherCoordinator.appIdentityCacheController.parallShortcutApps()
        let shortcutMatches = shortcuts.filter { $0.matches(anyOf: identifiers) }
        if shortcutMatches.count == 1,
           let shortcut = shortcutMatches.first {
            identifiers.formUnion(shortcut.aliases)
        }

        if let launchURL = switcherLaunchURL(for: SwitcherKnownApp(id: storedID, name: "")) {
            addBundleIdentifiers(from: launchURL, to: &identifiers)
        }

        if FileManager.default.fileExists(atPath: launchID) {
            addBundleIdentifiers(from: URL(fileURLWithPath: launchID), to: &identifiers)
        }

        return identifiers.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func addBundleIdentifiers(from url: URL, to identifiers: inout Set<String>) {
        if let bundlePath = normalizedPath(url) {
            identifiers.insert(bundlePath)
        }

        guard let bundle = Bundle(url: url) else {
            return
        }

        if let bundleIdentifier = bundle.bundleIdentifier,
           !bundleIdentifier.isEmpty {
            identifiers.insert(bundleIdentifier)
        }
        if let executablePath = normalizedPath(bundle.executableURL) {
            identifiers.insert(executablePath)
        }
    }

    func switcherApplication(
        forStoredID storedID: String,
        runningRecords: [SwitcherRunningAppRecord],
        runningAppsByID: [String: NSRunningApplication]
    ) -> NSRunningApplication? {
        for equivalentID in switcherEquivalentIdentifiers(forStoredID: storedID) {
            if let application = runningAppsByID[equivalentID] {
                return application
            }
        }

        return switcherRunningRecord(forStoredID: storedID, runningRecords: runningRecords)?.application
    }

    func switcherRunningRecord(
        forStoredID storedID: String,
        runningRecords: [SwitcherRunningAppRecord]
    ) -> SwitcherRunningAppRecord? {
        let identifiers = switcherEquivalentIdentifiers(forStoredID: storedID)
        if let directMatch = runningRecords.first(where: { identifiers.contains($0.id) }) {
            return directMatch
        }

        let aliasMatches = runningRecords.filter { record in
            !record.aliases.isDisjoint(with: identifiers)
        }
        guard aliasMatches.count == 1 else {
            return nil
        }
        return aliasMatches.first
    }

    func switcherRunningApplication(
        for item: SwitcherItem,
        runningRecords: [SwitcherRunningAppRecord]
    ) -> NSRunningApplication? {
        if let application = item.application,
           !application.isTerminated {
            return application
        }

        if let record = switcherRunningRecord(forStoredID: item.id, runningRecords: runningRecords) {
            return record.application
        }

        guard let launchPath = normalizedPath(item.launchURL) else {
            return nil
        }

        let pathMatches = runningRecords.filter { record in
            record.aliases.contains(launchPath) ||
                normalizedPath(record.application.bundleURL) == launchPath ||
                normalizedPath(record.application.executableURL) == launchPath
        }
        guard pathMatches.count == 1 else {
            return nil
        }
        return pathMatches[0].application
    }

    func switcherRecord(
        _ record: SwitcherRunningAppRecord,
        isAssignedBy storedIDs: Set<String>,
        runningRecords: [SwitcherRunningAppRecord]
    ) -> Bool {
        for storedID in storedIDs {
            let identifiers = switcherEquivalentIdentifiers(forStoredID: storedID)
            if identifiers.contains(record.id) || !record.aliases.isDisjoint(with: identifiers) {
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
        if let override = app.switcherCoordinator.displayNameByPID[application.processIdentifier] {
            return override
        }

        return application.bundleURL?.deletingPathExtension().lastPathComponent ??
            application.localizedName ??
            application.bundleIdentifier ??
            application.executableURL?.lastPathComponent ??
            "Unknown App"
    }

    func switcherIcon(for application: NSRunningApplication) -> NSImage? {
        if let iconPath = app.switcherCoordinator.iconPathByPID[application.processIdentifier],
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
}
