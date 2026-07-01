import Foundation

enum SettingsMutationError: Error, Equatable {
    case cannotRemoveLastCollection
    case invalidCollectionIndex
    case invalidCollectionKey
    case duplicateShortcut
}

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
}
