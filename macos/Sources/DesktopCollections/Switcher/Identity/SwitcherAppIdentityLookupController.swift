import AppKit
import Foundation

final class SwitcherAppIdentityLookupController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func sortSwitcherApplications(_ lhs: NSRunningApplication, _ rhs: NSRunningApplication) -> Bool {
        let lhsUsage = app.switcherCoordinator.activationController.usageScore(for: lhs)
        let rhsUsage = app.switcherCoordinator.activationController.usageScore(for: rhs)
        if lhsUsage != rhsUsage {
            return lhsUsage > rhsUsage
        }

        let lhsName = switcherAppName(for: lhs)
        let rhsName = switcherAppName(for: rhs)
        return lhsName.localizedCaseInsensitiveCompare(rhsName) == .orderedAscending
    }

    func sortSwitcherItems(_ lhs: SwitcherItem, _ rhs: SwitcherItem) -> Bool {
        let lhsUsage = app.switcherCoordinator.activationController.usageScore(for: lhs)
        let rhsUsage = app.switcherCoordinator.activationController.usageScore(for: rhs)
        if lhsUsage != rhsUsage {
            return lhsUsage > rhsUsage
        }

        if lhs.isRunning != rhs.isRunning {
            return lhs.isRunning
        }

        return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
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
        "__desktopcollections_runtime_pid__:\(application.processIdentifier):\(stableID)"
    }

    func stableIDFromSwitcherRuntimeIdentifier(_ id: String) -> String? {
        let prefix = "__desktopcollections_runtime_pid__:"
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
            if let targetURL = cachedApplicationURL(forBundleIdentifier: shortcut.targetBundleID),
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
        sanitizedIdentityLine: String?
    ) -> ParallShortcutApp? {
        let candidates = parallShortcutCandidates(
            for: application,
            stableID: stableID,
            shortcuts: shortcuts
        )
        guard !candidates.isEmpty,
              let sanitizedIdentityLine else {
            return nil
        }

        let matchedBundleIDs = Set(sanitizedIdentityLine.split(whereSeparator: \.isWhitespace).map(String.init))
        let matches = candidates.filter { matchedBundleIDs.contains($0.bundleID) }
        return matches.count == 1 ? matches[0] : nil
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
        guard let url else {
            return nil
        }
        let rawPath = url.path
        guard !rawPath.isEmpty else {
            return nil
        }
        if let cached = app.switcherCoordinator.appIdentityService.standardizedPathByRawPath[rawPath] {
            return cached
        }
        let standardized = url.standardizedFileURL.path
        guard !standardized.isEmpty else {
            return nil
        }
        app.switcherCoordinator.appIdentityService.standardizedPathByRawPath[rawPath] = standardized
        return standardized
    }

    private func cachedApplicationURL(forBundleIdentifier bundleIdentifier: String) -> URL? {
        guard !bundleIdentifier.isEmpty else {
            return nil
        }
        if let cached = app.switcherCoordinator.appIdentityService.applicationURLByBundleID[bundleIdentifier] {
            return cached
        }
        let resolved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
        app.switcherCoordinator.appIdentityService.applicationURLByBundleID[bundleIdentifier] = resolved
        return resolved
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
        let cacheKey = "\(entry.id)\u{1F}\(entry.name)"
        if let cached = app.switcherCoordinator.appIdentityService.launchURLByStoredID[cacheKey] {
            return cached
        }
        let resolved = resolveSwitcherLaunchURL(for: entry)
        app.switcherCoordinator.appIdentityService.launchURLByStoredID[cacheKey] = resolved
        return resolved
    }

    private func resolveSwitcherLaunchURL(for entry: SwitcherKnownApp) -> URL? {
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

        if let bundleURL = cachedApplicationURL(forBundleIdentifier: launchID) {
            return bundleURL
        }

        let displayNameMatches = shortcuts.filter { $0.displayName == entry.name }
        if displayNameMatches.count == 1 {
            return displayNameMatches[0].bundleURL
        }

        return nil
    }

    func switcherEquivalentIdentifiers(forStoredID storedID: String) -> Set<String> {
        if let cached = app.switcherCoordinator.appIdentityService.equivalentIdentifiersByStoredID[storedID] {
            return cached
        }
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

        let filtered = identifiers.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        app.switcherCoordinator.appIdentityService.equivalentIdentifiersByStoredID[storedID] = filtered
        return filtered
    }

    func switcherIdentityQuery(
        forStoredID storedID: String,
        equivalentIdentifiers: Set<String>? = nil
    ) -> SwitcherIdentityQuery {
        if equivalentIdentifiers == nil,
           let cached = app.switcherCoordinator.appIdentityService.identityQueryByStoredID[storedID] {
            return cached
        }
        let stableID = stableIDFromSwitcherRuntimeIdentifier(storedID) ?? storedID
        var query = SwitcherIdentityQuery.storedApp(
            storedID: storedID,
            stableID: stableID,
            equivalentIdentifiers: equivalentIdentifiers ?? switcherEquivalentIdentifiers(forStoredID: storedID)
        )
        if query.requiresExactApplicationInstance {
            // /Applications/Safari.app is a link, and a running Safari reports where it leads.
            query.directIdentifiers.insert(URL(fileURLWithPath: stableID).resolvingSymlinksInPath().path)
        }
        if equivalentIdentifiers == nil {
            app.switcherCoordinator.appIdentityService.identityQueryByStoredID[storedID] = query
        }
        return query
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

    func switcherRunningRecord(
        forStoredID storedID: String,
        runningRecords: [SwitcherRunningAppRecord]
    ) -> SwitcherRunningAppRecord? {
        return SwitcherIdentityMatcher.uniqueMatch(
            for: switcherIdentityQuery(forStoredID: storedID),
            in: runningRecords,
            id: \.id,
            aliases: \.aliases
        )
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
        return nil
    }

    func switcherRecord(
        _ record: SwitcherRunningAppRecord,
        isAssignedBy storedIDs: Set<String>,
        runningRecords: [SwitcherRunningAppRecord]
    ) -> Bool {
        storedIDs.contains { storedID in
            switcherRunningRecord(forStoredID: storedID, runningRecords: runningRecords)?.id == record.id
        }
    }

    func recordsNotAssigned(
        in records: [SwitcherRunningAppRecord],
        storedIDs: Set<String>
    ) -> [SwitcherRunningAppRecord] {
        guard !storedIDs.isEmpty else {
            return records
        }
        let assignedRecordIDs = Set(storedIDs.compactMap { storedID in
            switcherRunningRecord(forStoredID: storedID, runningRecords: records)?.id
        })
        return records.filter { !assignedRecordIDs.contains($0.id) }
    }

    func sortedCandidateRecords(
        in records: [SwitcherRunningAppRecord],
        excluding storedIDs: Set<String>
    ) -> [SwitcherRunningAppRecord] {
        recordsNotAssigned(in: records, storedIDs: storedIDs).sorted {
            sortSwitcherApplications($0.application, $1.application)
        }
    }

    func switcherAppName(for record: SwitcherRunningAppRecord) -> String {
        let name = customSwitcherAppName(for: record.id) ?? switcherOriginalName(for: record)
        guard record.usesRuntimeIdentifier else {
            return name
        }
        return "\(name) (PID \(record.application.processIdentifier))"
    }

    func switcherAppName(for application: NSRunningApplication) -> String {
        if let id = switcherAppIdentifier(for: application),
           let customName = customSwitcherAppName(for: id) {
            return customName
        }
        return switcherOriginalName(for: application)
    }

    func switcherOriginalName(for record: SwitcherRunningAppRecord) -> String {
        record.displayNameOverride ?? switcherOriginalName(for: record.application)
    }

    func switcherOriginalName(for application: NSRunningApplication) -> String {
        if let override = app.switcherCoordinator.appIdentityService.displayNameByPID[application.processIdentifier] {
            return override
        }

        return application.bundleURL?.deletingPathExtension().lastPathComponent ??
            application.localizedName ??
            application.bundleIdentifier ??
            application.executableURL?.lastPathComponent ??
            "Unknown App"
    }

    func switcherDisplayName(for entry: SwitcherKnownApp) -> String {
        customSwitcherAppName(for: entry.id) ?? entry.name
    }

    func customSwitcherAppName(for id: String) -> String? {
        let normalizedID = stableIDFromSwitcherRuntimeIdentifier(id) ?? id
        return app.settings.switcherAppDisplayNames?[id] ??
            app.settings.switcherAppDisplayNames?[normalizedID]
    }

    func switcherIcon(for application: NSRunningApplication) -> NSImage? {
        if let iconPath = app.switcherCoordinator.appIdentityService.iconPathByPID[application.processIdentifier],
           let cached = SwitcherIconCache.shared.icon(forFilePath: iconPath) {
            return cached
        }
        return SwitcherIconCache.shared.icon(forApplication: application)
    }

    func switcherIcon(for item: SwitcherItem) -> NSImage? {
        if let iconPath = SwitcherIconSourceResolver.preferredPath(for: item),
           let cached = SwitcherIconCache.shared.icon(forFilePath: iconPath) {
            return cached
        }

        if let application = item.application,
           let icon = switcherIcon(for: application) {
            return icon
        }

        return NSImage(named: NSImage.applicationIconName)
    }
}
