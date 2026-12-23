import Foundation

final class SettingsService {
    private let store: SettingsStore
    var current: AppSettings

    init(store: SettingsStore = SettingsStore()) {
        self.store = store
        current = AppSettings(selectedConfigurationID: nil, configurations: [])
    }

    var settingsURL: URL {
        store.settingsURL
    }

    var loadProblem: String? {
        store.loadProblem
    }

    @discardableResult
    func load(displays: [DisplayInfo]) -> AppSettings {
        current = store.load(displays: displays)
        return current
    }

    @discardableResult
    func save() -> Bool {
        store.save(current)
    }

    func scheduleSave(delay: TimeInterval = 0.15, onCompletion: ((Bool) -> Void)? = nil) {
        store.scheduleSave(current, delay: delay, onCompletion: onCompletion)
    }

    @discardableResult
    func flush() -> Bool {
        store.flush()
    }

    @discardableResult
    func save(_ settings: AppSettings) -> Bool {
        current = settings
        return save()
    }

    func resetPreferences() {
        SettingsReset.resetPreferences(&current)
    }

    func factoryReset(displays: [DisplayInfo]) {
        current = SettingsReset.factorySettings(displays: displays, replacing: current)
        store.discardDamagedFile()
    }

    func addMissingDisplayAssignments(displays: [DisplayInfo]) {
        Self.addMissingDisplayAssignments(&current, displays: displays)
    }

    @discardableResult
    func resetDesktopAssignments(displays: [DisplayInfo]) -> Int {
        Self.resetDesktopAssignments(&current, displays: displays)
    }

    @discardableResult
    func addConfiguration(displays: [DisplayInfo], selectedConfiguration: DesktopConfiguration?) -> DesktopConfiguration {
        let defaultCollectionCount = SettingsStore.defaultCollectionCount(displays: displays)
        let collectionIndex = current.configurations.count
        let assignments: [String: Int]
        if collectionIndex < defaultCollectionCount {
            assignments = SettingsStore.defaultAssignments(
                displays: displays,
                collectionIndex: collectionIndex,
                collectionCount: defaultCollectionCount
            )
        } else {
            assignments = selectedConfiguration?.assignments ?? [:]
        }

        let configuration = DesktopConfiguration(
            id: UUID(),
            name: "Collection \(current.configurations.count + 1)",
            assignments: assignments
        )
        current.configurations.append(configuration)
        current.selectedConfigurationID = configuration.id
        return configuration
    }

    func removeConfiguration(at index: Int) throws {
        guard current.configurations.count > 1 else {
            throw SettingsMutationError.cannotRemoveLastCollection
        }
        guard current.configurations.indices.contains(index) else {
            throw SettingsMutationError.invalidCollectionIndex
        }

        let removedConfiguration = current.configurations.remove(at: index)
        if var collectionApps = current.switcherCollectionApps {
            collectionApps.removeValue(forKey: removedConfiguration.id.uuidString)
            current.switcherCollectionApps = collectionApps.isEmpty ? nil : collectionApps
        }
        current.selectedConfigurationID = current.configurations.first?.id
    }

    func selectConfiguration(at index: Int) throws -> DesktopConfiguration {
        guard current.configurations.indices.contains(index) else {
            throw SettingsMutationError.invalidCollectionIndex
        }

        let configuration = current.configurations[index]
        current.selectedConfigurationID = configuration.id
        return configuration
    }

    func selectConfiguration(id: UUID) throws {
        guard current.configurations.contains(where: { $0.id == id }) else {
            throw SettingsMutationError.invalidCollectionIndex
        }
        current.selectedConfigurationID = id
    }

    @discardableResult
    func ensureSelectedConfiguration() -> Int? {
        if let selectedID = current.selectedConfigurationID,
           let index = current.configurations.firstIndex(where: { $0.id == selectedID }) {
            return index
        }

        current.selectedConfigurationID = current.configurations.first?.id
        return current.configurations.isEmpty ? nil : 0
    }

    @discardableResult
    func moveConfiguration(from sourceIndex: Int, to proposedDestinationIndex: Int) throws -> DesktopConfiguration {
        guard current.configurations.indices.contains(sourceIndex) else {
            throw SettingsMutationError.invalidCollectionIndex
        }

        let movedConfiguration = current.configurations.remove(at: sourceIndex)
        var destinationIndex = proposedDestinationIndex
        if sourceIndex < destinationIndex {
            destinationIndex -= 1
        }
        destinationIndex = max(0, min(destinationIndex, current.configurations.count))

        current.configurations.insert(movedConfiguration, at: destinationIndex)
        current.selectedConfigurationID = movedConfiguration.id
        return movedConfiguration
    }

    @discardableResult
    func renameConfiguration(at index: Int, to name: String) throws -> Bool {
        guard current.configurations.indices.contains(index) else {
            throw SettingsMutationError.invalidCollectionIndex
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              current.configurations[index].name != trimmedName else {
            return false
        }

        current.configurations[index].name = trimmedName
        current.selectedConfigurationID = current.configurations[index].id
        return true
    }

    func updateDesktopAssignment(configurationIndex: Int, displayID: String, desktopNumber: Int) throws {
        guard current.configurations.indices.contains(configurationIndex) else {
            throw SettingsMutationError.invalidCollectionIndex
        }
        current.configurations[configurationIndex].assignments[displayID] = desktopNumber
    }

    func setMonitorName(_ name: String?, displayID: String) {
        Self.setOptionalName(name, key: displayID, values: &current.monitorNames)
    }

    func setDesktopName(_ name: String?, desktopNumber: Int) {
        Self.setOptionalName(name, key: String(desktopNumber), values: &current.desktopNames)
    }

    func setAutomaticSpaceManagementEnabled(_ enabled: Bool) {
        current.automaticallyManageSpacesForCollections = enabled
    }

    func setPreferredBrowser(_ browser: LinkBrowserReference?, configurationIndex: Int) throws {
        guard current.configurations.indices.contains(configurationIndex) else {
            throw SettingsMutationError.invalidCollectionIndex
        }
        current.configurations[configurationIndex].preferredBrowser = browser
    }

    func setLinkRoutingFallbackBrowser(_ browser: LinkBrowserReference?) {
        current.linkRoutingFallbackBrowser = browser
    }

    func setLinkRoutingPreferredBrowserFamily(_ family: String?) {
        current.linkRoutingPreferredBrowserFamily = family
    }

    func setLinkRoutingUseAnyAssignedBrowserFallback(_ enabled: Bool) {
        current.linkRoutingUseAnyAssignedBrowserFallback = enabled
    }

    @discardableResult
    func cycleConfiguration(from currentIndex: Int, delta: Int) throws -> DesktopConfiguration {
        guard !current.configurations.isEmpty else {
            throw SettingsMutationError.invalidCollectionIndex
        }

        let count = current.configurations.count
        let nextIndex = (currentIndex + delta + count) % count
        return try selectConfiguration(at: nextIndex)
    }

    func setShortcut(_ shortcut: KeyboardShortcut, for kind: ShortcutKind) throws {
        if activeShortcuts(excluding: kind).contains(where: { $0.conflicts(with: shortcut) }) ||
            DirectCollectionShortcutPolicy.reserves(shortcut) {
            throw SettingsMutationError.duplicateShortcut
        }

        switch kind {
        case .previous:
            current.previousShortcut = shortcut
        case .next:
            current.nextShortcut = shortcut
        case .show:
            current.showShortcut = shortcut
        case .restore:
            current.restoreShortcut = shortcut
        case .windowSwitcher:
            current.windowSwitcherShortcut = shortcut
        }
        current.disabledShortcuts?.removeAll { $0 == kind }
        if current.disabledShortcuts?.isEmpty == true {
            current.disabledShortcuts = nil
        }
    }

    func disableShortcut(_ kind: ShortcutKind) {
        var disabled = Set(current.disabledShortcuts ?? [])
        disabled.insert(kind)
        current.disabledShortcuts = ShortcutKind.allCases.filter(disabled.contains)
    }

    func defaultShortcut(for kind: ShortcutKind) -> KeyboardShortcut {
        switch kind {
        case .previous: .defaultPrevious
        case .next: .defaultNext
        case .show: .defaultShow
        case .restore: .defaultRestore
        case .windowSwitcher: .defaultWindowSwitcher
        }
    }

    func resetShortcut(for kind: ShortcutKind) throws {
        try setShortcut(defaultShortcut(for: kind), for: kind)
    }

    func conflictingShortcutKind(
        for shortcut: KeyboardShortcut,
        excluding excludedKind: ShortcutKind
    ) -> ShortcutKind? {
        for kind in ShortcutKind.allCases where kind != excludedKind {
            if let existing = self.shortcut(for: kind),
               existing.conflicts(with: shortcut) {
                return kind
            }
        }
        return nil
    }

    func shortcut(for kind: ShortcutKind) -> KeyboardShortcut? {
        guard !(current.disabledShortcuts ?? []).contains(kind) else {
            return nil
        }

        switch kind {
        case .previous: return current.previousShortcut ?? .defaultPrevious
        case .next: return current.nextShortcut ?? .defaultNext
        case .show: return current.showShortcut ?? .defaultShow
        case .restore: return current.restoreShortcut ?? .defaultRestore
        case .windowSwitcher: return current.windowSwitcherShortcut ?? .defaultWindowSwitcher
        }
    }

    func activeShortcuts(excluding excludedKind: ShortcutKind? = nil) -> [KeyboardShortcut] {
        ShortcutKind.allCases.compactMap { kind in
            kind == excludedKind ? nil : shortcut(for: kind)
        }
    }

    func setSwitcherAppDisplayName(_ name: String?, for id: String) {
        Self.setOptionalName(name, key: id, values: &current.switcherAppDisplayNames)
    }

    func setSpacesMissionControlWaitTime(_ waitTime: Double) {
        current.spacesMissionControlWaitTime = waitTime
    }

    private static func setOptionalName(
        _ name: String?,
        key: String,
        values: inout [String: String]?
    ) {
        let normalizedName = WorkspaceNameFormatter.normalizedName(name)
        if let normalizedName {
            var updatedValues = values ?? [:]
            updatedValues[key] = normalizedName
            values = updatedValues
            return
        }

        values?[key] = nil
        if values?.isEmpty == true {
            values = nil
        }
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
