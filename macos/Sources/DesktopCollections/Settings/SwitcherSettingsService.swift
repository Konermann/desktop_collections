import Foundation

extension SettingsService {
    func setSwitcherEverywhereAppsDisplayMode(_ mode: SwitcherEverywhereAppsDisplayMode) {
        current.switcherEverywhereAppsDisplayMode = mode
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

    /// A hidden app keeps its other places, so that they are there when it appears again.
    func setSwitcherApplicationHidden(_ entry: SwitcherKnownApp, isHidden: Bool) {
        var blocklist = (current.switcherBlocklist ?? []).filter { $0.id != entry.id }
        if isHidden {
            blocklist.append(SwitcherBlockedApp(id: entry.id, name: entry.name))
        }
        current.switcherBlocklist = blocklist.isEmpty ? nil : blocklist.sorted {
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

    /// Puts an app into a collection, Quick Access or "Only in search", or takes it out.
    /// An app that shows up only in the search has no other place. A new place shows a hidden app again.
    func setSwitcherApplication(_ entry: SwitcherKnownApp, inCollectionKey key: String, isOn: Bool) {
        guard AppCoordinator.switcherGlobalCollectionKeys.contains(key) ||
                current.configurations.contains(where: { $0.id.uuidString == key }) else {
            return
        }
        let searchOnly = AppCoordinator.switcherSearchOnlyKey
        var places = current.switcherCollectionApps ?? [:]
        for place in places.keys where place == key || isOn && (key == searchOnly || place == searchOnly) {
            places[place]?.removeAll { $0.id == entry.id }
        }
        if isOn {
            places[key] = ((places[key] ?? []) + [entry]).sorted(by: Self.sortSwitcherKnownApps)
            setSwitcherApplicationHidden(entry, isHidden: false)
        }
        places = places.filter { !$0.value.isEmpty }
        current.switcherCollectionApps = places.isEmpty ? nil : places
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
