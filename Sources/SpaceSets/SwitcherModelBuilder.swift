import Foundation

struct SwitcherModelRunningItem {
    var id: String
    var aliases: Set<String>
    var item: SwitcherItem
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

    func buildRows() -> [SwitcherCollectionRow] {
        let validCollectionIDs = Set(configurations.map { $0.id.uuidString })
        let sharedEntries = (collectionApps[everyCollectionKey] ?? [])
            .filter(shouldIncludeStoredApp)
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
            let sharedItems = storedItems(for: sharedEntries)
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

        return rows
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
        if storedIDs.contains(candidate.id) {
            return true
        }

        for storedID in storedIDs {
            if runningItem(forStoredID: storedID)?.id == candidate.id {
                return true
            }
        }

        return false
    }

    private func runningItem(forStoredID storedID: String) -> SwitcherModelRunningItem? {
        if let directMatch = runningItems.first(where: { $0.id == storedID }) {
            return directMatch
        }

        let aliasMatches = runningItems.filter { item in
            item.aliases.contains(storedID)
        }
        guard aliasMatches.count == 1 else {
            return nil
        }
        return aliasMatches.first
    }
}
