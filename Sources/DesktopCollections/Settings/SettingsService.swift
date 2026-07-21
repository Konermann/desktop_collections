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

    func resetPreferences() {
        SettingsReset.resetPreferences(&current)
    }

    func factoryReset(displays: [DisplayInfo]) {
        current = SettingsReset.factorySettings(displays: displays)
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

        current.configurations.remove(at: index)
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
        if activeShortcuts(excluding: kind).contains(shortcut) {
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

    func setSwitcherApplyCollectionWhileBrowsing(_ isEnabled: Bool) {
        current.switcherApplyCollectionWhileBrowsing = isEnabled
    }

    func setSwitcherEverywhereAppsDisplayMode(_ mode: SwitcherEverywhereAppsDisplayMode) {
        current.switcherEverywhereAppsDisplayMode = mode
    }

    func setSwitcherReopenRunningAppsWithoutWindows(_ isEnabled: Bool) {
        current.switcherReopenRunningAppsWithoutWindows = isEnabled
    }

    func setSwitcherAdaptiveAppSizing(_ isEnabled: Bool) { current.switcherAdaptiveAppSizing = isEnabled }

    func setSwitcherFitIconSizesToAvailableSpace(_ isEnabled: Bool) { current.switcherFitIconSizesToAvailableSpace = isEnabled }

    func setSwitcherUsageIconSizeRange(_ range: SwitcherIconSizeRange) {
        current.switcherUsageIconSizeRange = range.normalized(for: .usage)
    }

    func setSwitcherFitToSpaceIconSizeRange(_ range: SwitcherIconSizeRange) {
        current.switcherFitToSpaceIconSizeRange = range.normalized(for: .fitToSpace)
    }

    func setSwitcherUsageTrackingEnabled(_ isEnabled: Bool) {
        current.switcherUsageTrackingEnabled = isEnabled
    }

    func setSwitcherConnectQuickAccessDuplicates(_ isEnabled: Bool) {
        current.switcherConnectQuickAccessDuplicates = isEnabled
    }

    func setSwitcherSearchAllCollections(_ isEnabled: Bool) {
        current.switcherSearchAllCollections = isEnabled
    }

    func setSwitcherAppDisplayName(_ name: String?, for id: String) {
        Self.setOptionalName(name, key: id, values: &current.switcherAppDisplayNames)
    }

    func setSpacesMissionControlWaitTime(_ waitTime: Double) {
        current.spacesMissionControlWaitTime = waitTime
    }

    func setSwitcherBlocklist(_ blocklist: [SwitcherBlockedApp]) {
        current.switcherBlocklist = blocklist.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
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

    func isSwitcherApplicationWindowPerCollection(_ id: String) -> Bool {
        (current.switcherWindowPerCollectionApps ?? []).contains { $0.id == id }
    }

    func setSwitcherApplicationWindowPerCollection(
        _ entry: SwitcherKnownApp,
        enabled: Bool
    ) {
        var entriesByID: [String: SwitcherKnownApp] = [:]
        for existingEntry in current.switcherWindowPerCollectionApps ?? [] {
            entriesByID[existingEntry.id] = existingEntry
        }
        if enabled {
            entriesByID[entry.id] = entry
        } else {
            entriesByID.removeValue(forKey: entry.id)
        }
        let entries = entriesByID.values.sorted(by: Self.sortSwitcherKnownApps)
        current.switcherWindowPerCollectionApps = entries.isEmpty ? nil : entries
    }

    func isSwitcherApplicationAssignedToAllDesktops(_ id: String) -> Bool {
        (current.switcherAllDesktopsApps ?? []).contains { $0.id == id }
    }

    func setSwitcherApplicationAssignedToAllDesktops(
        _ entry: SwitcherKnownApp,
        enabled: Bool
    ) {
        var entriesByID: [String: SwitcherKnownApp] = [:]
        for existingEntry in current.switcherAllDesktopsApps ?? [] {
            entriesByID[existingEntry.id] = existingEntry
        }
        if enabled {
            entriesByID[entry.id] = entry
        } else {
            entriesByID.removeValue(forKey: entry.id)
        }
        let entries = entriesByID.values.sorted(by: Self.sortSwitcherKnownApps)
        current.switcherAllDesktopsApps = entries.isEmpty ? nil : entries
    }

    @discardableResult
    func addSwitcherApplication(
        _ entry: SwitcherKnownApp,
        toCollectionKey collectionKey: String,
        globalCollectionKeys: Set<String>
    ) throws -> Bool {
        let validCollectionIDs = Set(current.configurations.map { $0.id.uuidString })
        guard globalCollectionKeys.contains(collectionKey) || validCollectionIDs.contains(collectionKey) else {
            throw SettingsMutationError.invalidCollectionKey
        }

        var collectionApps = current.switcherCollectionApps ?? [:]
        var knownByID: [String: SwitcherKnownApp] = [:]
        for knownApp in collectionApps[collectionKey] ?? [] {
            knownByID[knownApp.id] = knownApp
        }

        guard knownByID[entry.id] != entry else {
            return false
        }

        knownByID[entry.id] = entry
        collectionApps[collectionKey] = knownByID.values.sorted(by: Self.sortSwitcherKnownApps)
        current.switcherCollectionApps = collectionApps
        return true
    }

    func removeSwitcherApplication(
        id: String,
        fromCollectionKey collectionKey: String,
        globalCollectionKeys: Set<String>
    ) throws -> SwitcherKnownApp? {
        let validCollectionIDs = Set(current.configurations.map { $0.id.uuidString })
        guard globalCollectionKeys.contains(collectionKey) || validCollectionIDs.contains(collectionKey) else {
            throw SettingsMutationError.invalidCollectionKey
        }

        var collectionApps = current.switcherCollectionApps ?? [:]
        guard var entries = collectionApps[collectionKey],
              let removedEntry = entries.first(where: { $0.id == id }) else {
            return nil
        }

        entries.removeAll { $0.id == id }
        if entries.isEmpty {
            collectionApps.removeValue(forKey: collectionKey)
        } else {
            collectionApps[collectionKey] = entries.sorted(by: Self.sortSwitcherKnownApps)
        }
        current.switcherCollectionApps = collectionApps.isEmpty ? nil : collectionApps
        return removedEntry
    }

    @discardableResult
    func forgetSwitcherApplication(id: String) -> SwitcherAppRemovalResult {
        guard !id.isEmpty else {
            return SwitcherAppRemovalResult()
        }

        var result = SwitcherAppRemovalResult()
        var collectionApps = current.switcherCollectionApps ?? [:]
        for collectionKey in Array(collectionApps.keys) {
            guard let entries = collectionApps[collectionKey] else {
                continue
            }
            let retainedEntries = entries.filter { $0.id != id }
            result.collectionAssignments += entries.count - retainedEntries.count
            if retainedEntries.isEmpty {
                collectionApps.removeValue(forKey: collectionKey)
            } else {
                collectionApps[collectionKey] = retainedEntries
            }
        }
        current.switcherCollectionApps = collectionApps.isEmpty ? nil : collectionApps

        let windowPolicies = current.switcherWindowPerCollectionApps ?? []
        let retainedWindowPolicies = windowPolicies.filter { $0.id != id }
        result.windowPolicies = windowPolicies.count - retainedWindowPolicies.count
        current.switcherWindowPerCollectionApps = retainedWindowPolicies.isEmpty ? nil : retainedWindowPolicies

        let allDesktopsPolicies = current.switcherAllDesktopsApps ?? []
        let retainedAllDesktopsPolicies = allDesktopsPolicies.filter { $0.id != id }
        result.allDesktopsPolicies = allDesktopsPolicies.count - retainedAllDesktopsPolicies.count
        current.switcherAllDesktopsApps = retainedAllDesktopsPolicies.isEmpty ? nil : retainedAllDesktopsPolicies

        let hiddenEntries = current.switcherBlocklist ?? []
        let retainedHiddenEntries = hiddenEntries.filter { $0.id != id }
        result.hiddenEntries = hiddenEntries.count - retainedHiddenEntries.count
        current.switcherBlocklist = retainedHiddenEntries.isEmpty ? nil : retainedHiddenEntries

        if current.switcherAppDisplayNames?.removeValue(forKey: id) != nil {
            result.displayNames = 1
        }
        if current.switcherAppDisplayNames?.isEmpty == true {
            current.switcherAppDisplayNames = nil
        }

        for index in current.configurations.indices where ApplicationLinkSettingsMutations.referenceMatches(
            current.configurations[index].preferredBrowser,
            id: id
        ) {
            current.configurations[index].preferredBrowser = nil
            result.browserOverrides += 1
        }
        if ApplicationLinkSettingsMutations.referenceMatches(current.linkRoutingFallbackBrowser, id: id) {
            current.linkRoutingFallbackBrowser = nil
            result.browserOverrides += 1
        }

        let linkRemoval = ApplicationLinkSettingsMutations.removeReferences(
            toAppID: id,
            settings: &current
        )
        result.codeEditorOverrides = linkRemoval.codeEditorOverrides
        result.appLinkTargets = linkRemoval.appLinkTargets

        return result
    }

    static func sortSwitcherKnownApps(_ lhs: SwitcherKnownApp, _ rhs: SwitcherKnownApp) -> Bool {
        lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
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
