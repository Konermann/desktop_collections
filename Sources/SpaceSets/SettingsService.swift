import Foundation

final class SettingsService {
    private let store: SettingsStore
    var current: AppSettings

    init(store: SettingsStore = SettingsStore()) {
        self.store = store
        current = AppSettings(selectedConfigurationID: nil, configurations: [])
    }

    @discardableResult
    func load(displays: [DisplayInfo]) -> AppSettings {
        current = store.load(displays: displays)
        return current
    }

    func save() {
        store.save(current)
    }

    func save(_ settings: AppSettings) {
        current = settings
        save()
    }

    func addMissingDisplayAssignments(displays: [DisplayInfo]) {
        Self.addMissingDisplayAssignments(&current, displays: displays)
    }

    @discardableResult
    func resetDesktopAssignments(displays: [DisplayInfo]) -> Int {
        Self.resetDesktopAssignments(&current, displays: displays)
    }

    static func addMissingDisplayAssignments(_ settings: inout AppSettings, displays: [DisplayInfo]) {
        let collectionCount = max(settings.configurations.count, SettingsStore.defaultCollectionCount(displays: displays))
        for index in settings.configurations.indices {
            for (displayIndex, display) in displays.enumerated() {
                if settings.configurations[index].assignments[display.id] == nil {
                    settings.configurations[index].assignments[display.id] = SettingsStore.defaultDesktopNumber(
                        displayIndex: displayIndex,
                        collectionIndex: index,
                        collectionCount: collectionCount
                    )
                }
            }
        }
    }

    @discardableResult
    static func resetDesktopAssignments(_ settings: inout AppSettings, displays: [DisplayInfo]) -> Int {
        let collectionCount = max(settings.configurations.count, 1)
        for collectionIndex in settings.configurations.indices {
            settings.configurations[collectionIndex].assignments = SettingsStore.defaultAssignments(
                displays: displays,
                collectionIndex: collectionIndex,
                collectionCount: collectionCount
            )
        }
        return collectionCount
    }
}
