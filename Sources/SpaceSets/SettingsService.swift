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
}
