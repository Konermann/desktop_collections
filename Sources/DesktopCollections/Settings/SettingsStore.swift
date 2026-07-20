import Foundation

final class SettingsStore {
    private static let currentQuickAccessKey = "__desktopcollections_every_collection__"
    private static let legacyQuickAccessKey = "__spacesets_every_collection__"
    private static let currentRuntimeIdentifierPrefix = "__desktopcollections_runtime_pid__:"
    private static let legacyRuntimeIdentifierPrefix = "__spacesets_runtime_pid__:"
    private static let currentBundleIdentifier = "local.desktopcollections.app"
    private static let legacyBundleIdentifier = "local.spacesets.app"
    private let url: URL

    var settingsURL: URL {
        url
    }

    init(url: URL? = nil) {
        self.url = url ?? Self.defaultURL()
    }

    func load(displays: [DisplayInfo]) -> AppSettings {
        if FileManager.default.fileExists(atPath: url.path) {
            secureExistingSettings()
            do {
                let data = try Data(contentsOf: url)
                var settings = try JSONDecoder().decode(AppSettings.self, from: data)
                guard !settings.configurations.isEmpty else {
                    throw SettingsFileError.emptyConfigurations
                }
                Self.prepareLoadedSettings(&settings, displays: displays)
                return settings
            } catch {
                preserveInvalidSettings(error: error)
            }
        }

        var settings = AppSettings(
            selectedConfigurationID: nil,
            configurations: Self.defaultConfigurations(displays: displays)
        )
        settings.selectedConfigurationID = settings.configurations.first?.id
        Self.prepareLoadedSettings(&settings, displays: displays)
        return settings
    }

    private func secureExistingSettings() {
        do {
            try SecureLocalStorage.prepareDirectory(url.deletingLastPathComponent())
            try SecureLocalStorage.hardenFile(at: url)
        } catch {
            NSLog("Desktop Collections could not secure the settings location: \(error.localizedDescription)")
        }
    }

    func save(_ settings: AppSettings) {
        do {
            let data = try Self.prettyJSONEncoder().encode(settings)
            try SecureLocalStorage.write(data, to: url)
        } catch {
            NSLog("Desktop Collections could not save settings: \(error.localizedDescription)")
        }
    }

    private func preserveInvalidSettings(error: Error) {
        let recoveryURL = url.deletingLastPathComponent().appendingPathComponent("settings.invalid.json")
        do {
            let data = try Data(contentsOf: url)
            try SecureLocalStorage.write(data, to: recoveryURL)
            NSLog(
                "Desktop Collections settings were invalid and preserved at \(recoveryURL.path): \(error.localizedDescription)"
            )
        } catch let preservationError {
            NSLog(
                "Desktop Collections settings were invalid (\(error.localizedDescription)) and could not be preserved: " +
                    preservationError.localizedDescription
            )
        }
    }

    private static func defaultURL() -> URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Desktop Collections", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    private static func prettyJSONEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    static func prepareLoadedSettings(_ settings: inout AppSettings, displays: [DisplayInfo]) {
        migrateLegacyProductIdentifiers(&settings)
        normalize(&settings, displays: displays)
        ensureShortcuts(&settings)
        if settings.linkRoutingUseAnyAssignedBrowserFallback == nil {
            settings.linkRoutingUseAnyAssignedBrowserFallback = true
        }
        if settings.codeLinkRoutingEnabled == nil {
            settings.codeLinkRoutingEnabled = true
        }
        if settings.sanitizeIncomingAppLinks == nil {
            settings.sanitizeIncomingAppLinks = true
        }
        if settings.automaticallyManageSpacesForCollections == nil {
            settings.automaticallyManageSpacesForCollections = true
        }
        if settings.switcherConnectQuickAccessDuplicates == nil {
            settings.switcherConnectQuickAccessDuplicates = true
        }
        if settings.switcherFitIconSizesToAvailableSpace == nil {
            settings.switcherFitIconSizesToAvailableSpace = true
        }
        settings.switcherUsageIconSizeRange =
            (settings.switcherUsageIconSizeRange ?? .defaultUsage).normalized(for: .usage)
        settings.switcherFitToSpaceIconSizeRange =
            (settings.switcherFitToSpaceIconSizeRange ?? .defaultFitToSpace).normalized(for: .fitToSpace)
        if settings.switcherUsageTrackingEnabled == nil {
            settings.switcherUsageTrackingEnabled = settings.switcherAdaptiveAppSizing ?? true
        }
        if settings.switcherSearchAllCollections == nil {
            settings.switcherSearchAllCollections = true
        }
    }

    private static func migrateLegacyProductIdentifiers(_ settings: inout AppSettings) {
        if var collectionApps = settings.switcherCollectionApps {
            let legacyQuickAccessApps = collectionApps.removeValue(forKey: legacyQuickAccessKey) ?? []
            collectionApps = collectionApps.mapValues { $0.map(migrateKnownApp) }
            if !legacyQuickAccessApps.isEmpty {
                let currentApps = collectionApps[currentQuickAccessKey] ?? []
                collectionApps[currentQuickAccessKey] = deduplicatedKnownApps(
                    currentApps + legacyQuickAccessApps.map(migrateKnownApp)
                )
            }
            settings.switcherCollectionApps = collectionApps
        }

        settings.switcherWindowPerCollectionApps = settings.switcherWindowPerCollectionApps?
            .map(migrateKnownApp)
        settings.switcherBlocklist = settings.switcherBlocklist?.map { entry in
            SwitcherBlockedApp(id: migrateAppID(entry.id), name: migratedAppName(entry.name, id: entry.id))
        }
        settings.switcherAppUsageCounts = migrateKeyedDictionary(settings.switcherAppUsageCounts)
        settings.switcherAppDisplayNames = migrateKeyedDictionary(settings.switcherAppDisplayNames)
        settings.linkRoutingFallbackBrowser = migrateBrowserReference(
            settings.linkRoutingFallbackBrowser
        )
        settings.codeLinkRoutingFallbackEditor = migrateBrowserReference(
            settings.codeLinkRoutingFallbackEditor
        )
        settings.appLinkTargets = settings.appLinkTargets?.map { target in
            AppLinkTarget(
                id: target.id,
                application: migrateBrowserReference(target.application) ?? target.application
            )
        }
        for index in settings.configurations.indices {
            settings.configurations[index].preferredBrowser = migrateBrowserReference(
                settings.configurations[index].preferredBrowser
            )
            settings.configurations[index].preferredCodeEditor = migrateBrowserReference(
                settings.configurations[index].preferredCodeEditor
            )
        }
    }

    private static func migrateKnownApp(_ app: SwitcherKnownApp) -> SwitcherKnownApp {
        SwitcherKnownApp(
            id: migrateAppID(app.id),
            name: migratedAppName(app.name, id: app.id)
        )
    }

    private static func migrateBrowserReference(
        _ reference: LinkBrowserReference?
    ) -> LinkBrowserReference? {
        guard let reference else {
            return nil
        }
        guard reference.id != legacyBundleIdentifier else {
            return nil
        }
        return LinkBrowserReference(
            id: migrateAppID(reference.id),
            name: migratedAppName(reference.name, id: reference.id),
            bundlePath: reference.bundlePath
        )
    }

    private static func migrateAppID(_ id: String) -> String {
        if id == legacyBundleIdentifier {
            return currentBundleIdentifier
        }
        guard id.hasPrefix(legacyRuntimeIdentifierPrefix) else {
            return id
        }
        return currentRuntimeIdentifierPrefix + id.dropFirst(legacyRuntimeIdentifierPrefix.count)
    }

    private static func migratedAppName(_ name: String, id: String) -> String {
        id == legacyBundleIdentifier && name == "SpaceSets" ? "Desktop Collections" : name
    }

    private static func migrateKeyedDictionary<Value>(
        _ dictionary: [String: Value]?
    ) -> [String: Value]? {
        guard let dictionary else {
            return nil
        }
        var migrated: [String: Value] = [:]
        for (key, value) in dictionary {
            migrated[migrateAppID(key)] = value
        }
        return migrated
    }

    private static func deduplicatedKnownApps(_ apps: [SwitcherKnownApp]) -> [SwitcherKnownApp] {
        var seenIDs = Set<String>()
        return apps.filter { seenIDs.insert($0.id).inserted }
    }

    private static func normalize(_ settings: inout AppSettings, displays: [DisplayInfo]) {
        let collectionCount = max(settings.configurations.count, Self.defaultCollectionCount(displays: displays))
        for index in settings.configurations.indices {
            for (displayIndex, display) in displays.enumerated() {
                if settings.configurations[index].assignments[display.id] == nil {
                    settings.configurations[index].assignments[display.id] = Self.defaultDesktopNumber(
                        displayIndex: displayIndex,
                        collectionIndex: index,
                        collectionCount: collectionCount
                    )
                }
            }
        }

        if settings.selectedConfigurationID == nil ||
            !settings.configurations.contains(where: { $0.id == settings.selectedConfigurationID }) {
            settings.selectedConfigurationID = settings.configurations.first?.id
        }
    }

    private static func ensureShortcuts(_ settings: inout AppSettings) {
        if settings.previousShortcut == nil {
            settings.previousShortcut = .defaultPrevious
        }
        if settings.nextShortcut == nil {
            settings.nextShortcut = .defaultNext
        }
        if settings.showShortcut == nil {
            settings.showShortcut = .defaultShow
        }
        if settings.restoreShortcut == nil {
            settings.restoreShortcut = .defaultRestore
        }
        if settings.windowSwitcherShortcut == nil || settings.windowSwitcherShortcut == .legacyWindowSwitcher {
            settings.windowSwitcherShortcut = .defaultWindowSwitcher
        }
    }

    static func defaultConfigurations(displays: [DisplayInfo]) -> [DesktopConfiguration] {
        let collectionCount = defaultCollectionCount(displays: displays)
        return (0..<collectionCount).map { collectionIndex in
            DesktopConfiguration(
                id: UUID(),
                name: "Collection \(collectionIndex + 1)",
                assignments: defaultAssignments(
                    displays: displays,
                    collectionIndex: collectionIndex,
                    collectionCount: collectionCount
                )
            )
        }
    }

    static func defaultCollectionCount(displays: [DisplayInfo]) -> Int {
        let displayCount = max(displays.count, 1)
        return max(1, 9 / displayCount)
    }

    static func defaultAssignments(displays: [DisplayInfo], collectionIndex: Int, collectionCount: Int) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: displays.enumerated().map { displayIndex, display in
            (
                display.id,
                defaultDesktopNumber(
                    displayIndex: displayIndex,
                    collectionIndex: collectionIndex,
                    collectionCount: collectionCount
                )
            )
        })
    }

    static func defaultDesktopNumber(displayIndex: Int, collectionIndex: Int, collectionCount: Int) -> Int {
        displayIndex * collectionCount + collectionIndex + 1
    }
}

private enum SettingsFileError: LocalizedError {
    case emptyConfigurations

    var errorDescription: String? {
        "The settings file contains no desktop collections."
    }
}
