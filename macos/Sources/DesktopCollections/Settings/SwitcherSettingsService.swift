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

    /// - Parameter choice: Nil for what the app does from the start.
    func setSwitcherApplicationWindowPerCollection(_ entry: SwitcherKnownApp, _ choice: Bool?) {
        func changed(_ entries: [SwitcherKnownApp]?, isListed: Bool) -> [SwitcherKnownApp]? {
            let entries = (entries ?? []).filter { $0.id != entry.id } + (isListed ? [entry] : [])
            return entries.isEmpty ? nil : entries.sorted(by: Self.sortSwitcherKnownApps)
        }
        current.switcherWindowPerCollectionApps = changed(
            current.switcherWindowPerCollectionApps, isListed: choice == true
        )
        current.switcherSharedWindowApps = changed(current.switcherSharedWindowApps, isListed: choice == false)
    }

    /// Puts an app into a collection, Quick Access or "Only in search", or takes it out.
    /// An app that shows up only in the search has no other place. A new place shows a hidden app again.
    func setSwitcherApplication(_ entry: SwitcherKnownApp, inCollectionKey key: String, isOn: Bool) {
        guard isPlace(key) else {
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

    private func isPlace(_ key: String) -> Bool {
        AppCoordinator.switcherGlobalCollectionKeys.contains(key) ||
            current.configurations.contains { $0.id.uuidString == key }
    }

    /// Puts an app into exactly these places, or nowhere without any. If the only one is gone, it stays where it is.
    func setSwitcherApplication(_ entry: SwitcherKnownApp, inCollectionKeys keys: Set<String>) {
        guard keys.isEmpty || keys.contains(where: isPlace) else {
            return
        }
        for key in Set((current.switcherCollectionApps ?? [:]).keys).subtracting(keys) {
            setSwitcherApplication(entry, inCollectionKey: key, isOn: false)
        }
        for key in keys {
            setSwitcherApplication(entry, inCollectionKey: key, isOn: true)
        }
        setSwitcherApplicationHidden(entry, isHidden: false)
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

        let windowPolicies = (current.switcherWindowPerCollectionApps ?? []) + (current.switcherSharedWindowApps ?? [])
        result.windowPolicies = windowPolicies.filter { $0.id == id }.count
        setSwitcherApplicationWindowPerCollection(SwitcherKnownApp(id: id, name: ""), nil)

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
