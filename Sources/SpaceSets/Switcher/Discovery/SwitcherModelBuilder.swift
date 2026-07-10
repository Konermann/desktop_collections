import Foundation

struct SwitcherModelRunningItem {
    var id: String
    var aliases: Set<String>
    var item: SwitcherItem
}

struct SwitcherCollectionModel {
    var rows: [SwitcherCollectionRow]
    var everywhereItems: [SwitcherItem]
}

struct SwitcherModelBuilder {
    var configurations: [DesktopConfiguration]
    var collectionApps: [String: [SwitcherKnownApp]]
    var blockedIDs: Set<String>
    var includeBlocked: Bool
    var runningItems: [SwitcherModelRunningItem]
    var everywhereMode: SwitcherEverywhereAppsDisplayMode
    var everyCollectionKey: String
    var everywhereConfiguration: DesktopConfiguration
    var itemForStoredApp: (SwitcherKnownApp, SwitcherModelRunningItem?) -> SwitcherItem
    var sortItems: (SwitcherItem, SwitcherItem) -> Bool
    var equivalentStoredIDs: (String) -> Set<String> = { [$0] }

    func buildRows() -> [SwitcherCollectionRow] {
        buildModel().rows
    }

    func buildModel() -> SwitcherCollectionModel {
        let validCollectionIDs = Set(configurations.map { $0.id.uuidString })
        let sharedEntries = (collectionApps[everyCollectionKey] ?? [])
            .filter(shouldIncludeStoredApp)
        let sharedItems = storedItems(for: sharedEntries)
        let sharedIDs = Set(sharedEntries.map(\.id))
        let globallyAssignedIDs = Set(collectionApps.flatMap { item in
            item.key == everyCollectionKey || validCollectionIDs.contains(item.key) ?
                item.value.map(\.id) :
                []
        })
        let unknownItems = runningItems.filter { runningItem in
            !isRunningItem(runningItem, assignedBy: globallyAssignedIDs)
        }

        var rows: [SwitcherCollectionRow] = []
        if everywhereMode == .separateTopRow {
            if !sharedItems.isEmpty {
                rows.append(SwitcherCollectionRow(
                    configurationIndex: -1,
                    configuration: everywhereConfiguration,
                    items: sharedItems,
                    isEverywhereRow: true
                ))
            }
        }

        for (configurationIndex, configuration) in configurations.enumerated() {
            let collectionEntries = (collectionApps[configuration.id.uuidString] ?? [])
                .filter { !sharedIDs.contains($0.id) }
                .filter(shouldIncludeStoredApp)
            let mergedSharedEntries = everywhereMode == .mergedIntoCollections ? sharedEntries : []
            let assignedEntries = collectionEntries + mergedSharedEntries
            var itemsByKey = itemsByDedupeKey(for: assignedEntries)

            if configurationIndex == 0 {
                for runningItem in unknownItems {
                    insertItem(runningItem.item, into: &itemsByKey)
                }
            }

            rows.append(SwitcherCollectionRow(
                configurationIndex: configurationIndex,
                configuration: configuration,
                items: sortedItems(from: itemsByKey)
            ))
        }

        return SwitcherCollectionModel(rows: rows, everywhereItems: sharedItems)
    }

    private func shouldIncludeStoredApp(_ entry: SwitcherKnownApp) -> Bool {
        includeBlocked || !blockedIDs.contains(entry.id)
    }

    private func storedItems(for entries: [SwitcherKnownApp]) -> [SwitcherItem] {
        sortedItems(from: itemsByDedupeKey(for: entries))
    }

    private func itemsByDedupeKey(for entries: [SwitcherKnownApp]) -> [String: SwitcherItem] {
        var itemsByKey: [String: SwitcherItem] = [:]
        for entry in entries {
            let runningItem = runningItem(forStoredID: entry.id)
            insertItem(itemForStoredApp(entry, runningItem), into: &itemsByKey)
        }
        return itemsByKey
    }

    private func insertItem(_ item: SwitcherItem, into itemsByKey: inout [String: SwitcherItem]) {
        let key = item.dedupeKey
        guard let existingItem = itemsByKey[key] else {
            itemsByKey[key] = item
            return
        }

        if sortItems(item, existingItem) {
            itemsByKey[key] = item
        }
    }

    private func sortedItems(from itemsByKey: [String: SwitcherItem]) -> [SwitcherItem] {
        Array(itemsByKey.values).sorted(by: sortItems)
    }

    private func isRunningItem(_ candidate: SwitcherModelRunningItem, assignedBy storedIDs: Set<String>) -> Bool {
        for storedID in storedIDs {
            let storedIDSet = storedIDsEquivalent(to: storedID)
            if storedIDSet.contains(candidate.id) || !candidate.aliases.isDisjoint(with: storedIDSet) {
                return true
            }

            if runningItem(forStoredID: storedID)?.id == candidate.id {
                return true
            }
        }

        return false
    }

    private func runningItem(forStoredID storedID: String) -> SwitcherModelRunningItem? {
        let storedIDSet = storedIDsEquivalent(to: storedID)
        if let directMatch = runningItems.first(where: { storedIDSet.contains($0.id) }) {
            return directMatch
        }

        let aliasMatches = runningItems.filter { item in
            !item.aliases.isDisjoint(with: storedIDSet)
        }
        guard aliasMatches.count == 1 else {
            return nil
        }
        return aliasMatches.first
    }

    private func storedIDsEquivalent(to storedID: String) -> Set<String> {
        var ids = equivalentStoredIDs(storedID)
        ids.insert(storedID)
        return ids
    }
}
