import Foundation

extension SettingsService {
    func setSwitcherApplyCollectionWhileBrowsing(_ isEnabled: Bool) {
        current.switcherApplyCollectionWhileBrowsing = isEnabled
    }

    func setSwitcherEverywhereAppsDisplayMode(_ mode: SwitcherEverywhereAppsDisplayMode) {
        current.switcherEverywhereAppsDisplayMode = mode
    }

    func setSwitcherReopenRunningAppsWithoutWindows(_ isEnabled: Bool) {
        current.switcherReopenRunningAppsWithoutWindows = isEnabled
    }

    func setSwitcherAdaptiveAppSizing(_ isEnabled: Bool) {
        current.switcherAdaptiveAppSizing = isEnabled
    }

    func setSwitcherFitIconSizesToAvailableSpace(_ isEnabled: Bool) {
        current.switcherFitIconSizesToAvailableSpace = isEnabled
    }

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

    func setSwitcherBlocklist(_ blocklist: [SwitcherBlockedApp]) {
        current.switcherBlocklist = blocklist.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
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
}
