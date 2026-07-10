import Foundation

final class SettingsStore {
    private let url: URL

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
        settings.switcherCollectionAppsAreManual = true
        Self.prepareLoadedSettings(&settings, displays: displays)
        return settings
    }

    private func secureExistingSettings() {
        do {
            try SecureLocalStorage.prepareDirectory(url.deletingLastPathComponent())
            try SecureLocalStorage.hardenFile(at: url)
        } catch {
            NSLog("SpaceSets could not secure the settings location: \(error.localizedDescription)")
        }
    }

    func save(_ settings: AppSettings) {
        do {
            let data = try Self.prettyJSONEncoder().encode(settings)
            try SecureLocalStorage.write(data, to: url)
        } catch {
            NSLog("SpaceSets could not save settings: \(error.localizedDescription)")
        }
    }

    private func preserveInvalidSettings(error: Error) {
        let recoveryURL = url.deletingLastPathComponent().appendingPathComponent("settings.invalid.json")
        do {
            let data = try Data(contentsOf: url)
            try SecureLocalStorage.write(data, to: recoveryURL)
            NSLog(
                "SpaceSets settings were invalid and preserved at \(recoveryURL.path): \(error.localizedDescription)"
            )
        } catch let preservationError {
            NSLog(
                "SpaceSets settings were invalid (\(error.localizedDescription)) and could not be preserved: " +
                    preservationError.localizedDescription
            )
        }
    }

    private static func defaultURL() -> URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SpaceSets", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    private static func prettyJSONEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    static func prepareLoadedSettings(_ settings: inout AppSettings, displays: [DisplayInfo]) {
        migrateToCurrentSchema(&settings, displays: displays)
        normalize(&settings, displays: displays)
        ensureShortcuts(&settings)
        settings.schemaVersion = AppSettings.currentSchemaVersion
    }

    private static func migrateToCurrentSchema(_ settings: inout AppSettings, displays: [DisplayInfo]) {
        guard settings.schemaVersion < AppSettings.currentSchemaVersion else {
            return
        }

        if settings.schemaVersion < 1 {
            migrateLegacyDefaultsIfNeeded(&settings, displays: displays)
            migrateManualSwitcherAssignmentsIfNeeded(&settings)
        }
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

    private static func migrateLegacyDefaultsIfNeeded(_ settings: inout AppSettings, displays: [DisplayInfo]) {
        guard settings.configurations.indices.allSatisfy({ legacyConfigurationName(for: $0) == settings.configurations[$0].name }),
              isLegacyDefaultConfiguration(settings, displays: displays) else {
            return
        }

        settings.configurations = Self.defaultConfigurations(displays: displays)
        settings.selectedConfigurationID = settings.configurations.first?.id
    }

    private static func migrateManualSwitcherAssignmentsIfNeeded(_ settings: inout AppSettings) {
        guard settings.switcherCollectionAppsAreManual != true else {
            return
        }

        settings.switcherCollectionApps = nil
        settings.switcherCollectionAppsAreManual = true
    }

    private static func isLegacyDefaultConfiguration(_ settings: AppSettings, displays: [DisplayInfo]) -> Bool {
        let displayCount = max(displays.count, 1)
        for (configurationIndex, configuration) in settings.configurations.enumerated() {
            for (displayIndex, display) in displays.enumerated() {
                let legacyDesktopNumber = configurationIndex * displayCount + displayIndex + 1
                guard configuration.assignments[display.id] == legacyDesktopNumber else {
                    return false
                }
            }
        }
        return true
    }

    private static func legacyConfigurationName(for index: Int) -> String {
        let letter = UnicodeScalar(65 + min(max(index, 0), 25)).map(Character.init) ?? "A"
        return "Configuration \(letter)"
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
        if settings.nativeCommandTabShortcut == nil {
            settings.nativeCommandTabShortcut = .defaultNativeCommandTab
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
