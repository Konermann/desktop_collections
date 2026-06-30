import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

final class SettingsStore {
    private let url: URL

    init() {
        let baseURL = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SpaceSets", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        self.url = baseURL.appendingPathComponent("settings.json")
    }

    func load(displays: [DisplayInfo]) -> AppSettings {
        if let data = try? Data(contentsOf: url),
           var settings = try? JSONDecoder().decode(AppSettings.self, from: data),
           !settings.configurations.isEmpty {
            Self.prepareLoadedSettings(&settings, displays: displays)
            return settings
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

    func save(_ settings: AppSettings) {
        do {
            let data = try JSONEncoder.pretty.encode(settings)
            try data.write(to: url, options: .atomic)
        } catch {
            NSLog("SpaceSets could not save settings: \(error.localizedDescription)")
        }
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
        let letter = Character(UnicodeScalar(65 + min(index, 25))!)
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

extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
