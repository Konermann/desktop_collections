import Foundation

extension SettingsService {
    func setSwitcherAutoHighlight(_ isEnabled: Bool) {
        current.switcherAutoHighlight = isEnabled
    }

    func setSwitcherApplyCollectionWhileBrowsing(_ isEnabled: Bool) {
        current.switcherApplyCollectionWhileBrowsing = isEnabled
    }

    func setSwitcherEverywhereAppsDisplayMode(_ mode: SwitcherEverywhereAppsDisplayMode) {
        current.switcherEverywhereAppsDisplayMode = mode
        current.switcherHideEveryCollectionAppsInViewer = mode == .hidden
    }

    func setSwitcherReopenRunningAppsWithoutWindows(_ isEnabled: Bool) {
        current.switcherReopenRunningAppsWithoutWindows = isEnabled
    }

    func setSpacesMissionControlWaitTime(_ waitTime: Double) {
        current.spacesMissionControlWaitTime = waitTime
    }

    func setSwitcherBlocklist(_ blocklist: [SwitcherBlockedApp]) {
        current.switcherBlocklist = blocklist.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    func isSwitcherApplicationAssignedToEveryCollection(_ id: String, everyCollectionKey: String) -> Bool {
        (current.switcherCollectionApps?[everyCollectionKey] ?? []).contains { $0.id == id }
    }

    @discardableResult
    func addSwitcherApplication(
        _ entry: SwitcherKnownApp,
        toCollectionKey collectionKey: String,
        everyCollectionKey: String
    ) throws -> Bool {
        let validCollectionIDs = Set(current.configurations.map { $0.id.uuidString })
        guard collectionKey == everyCollectionKey || validCollectionIDs.contains(collectionKey) else {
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
        if collectionKey == everyCollectionKey {
            for key in validCollectionIDs {
                guard var entries = collectionApps[key] else {
                    continue
                }
                entries.removeAll { $0.id == entry.id }
                if entries.isEmpty {
                    collectionApps.removeValue(forKey: key)
                } else {
                    collectionApps[key] = entries.sorted(by: Self.sortSwitcherKnownApps)
                }
            }
        }
        current.switcherCollectionApps = collectionApps
        current.switcherCollectionAppsAreManual = true
        return true
    }

    func removeSwitcherApplication(
        id: String,
        fromCollectionKey collectionKey: String,
        everyCollectionKey: String
    ) throws -> SwitcherKnownApp? {
        let validCollectionIDs = Set(current.configurations.map { $0.id.uuidString })
        guard collectionKey == everyCollectionKey || validCollectionIDs.contains(collectionKey) else {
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
        current.switcherCollectionAppsAreManual = true
        return removedEntry
    }

    static func sortSwitcherKnownApps(_ lhs: SwitcherKnownApp, _ rhs: SwitcherKnownApp) -> Bool {
        lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }
}
