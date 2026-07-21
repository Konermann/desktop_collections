import Foundation

struct SwitcherModelRunningItem {
    var id: String
    var aliases: Set<String>
    var item: SwitcherItem
}

struct SwitcherCollectionModel {
    var rows: [SwitcherCollectionRow]
    var everywhereItems: [SwitcherItem]
    var searchOnlyItems: [SwitcherItem] = []
}

struct SwitcherModelBuilder {
    var configurations: [DesktopConfiguration]
    var collectionApps: [String: [SwitcherKnownApp]]
    var blockedIDs: Set<String>
    var includeBlocked: Bool
    var runningItems: [SwitcherModelRunningItem]
    var everywhereMode: SwitcherEverywhereAppsDisplayMode
    var quickAccessKey: String
    var searchOnlyKey: String
    var allDesktopsAppIDs: Set<String>
    var everywhereConfiguration: DesktopConfiguration
    var itemForStoredApp: (SwitcherKnownApp, SwitcherModelRunningItem?) -> SwitcherItem
    var sortItems: (SwitcherItem, SwitcherItem) -> Bool
    var identityQueryForStoredID: (String) -> SwitcherIdentityQuery = {
        SwitcherIdentityQuery(directIdentifiers: [$0], aliasIdentifiers: [$0])
    }

    func buildModel() -> SwitcherCollectionModel {
        let validCollectionIDs = Set(configurations.map { $0.id.uuidString })
        let sharedEntries = (collectionApps[quickAccessKey] ?? [])
            .filter(shouldIncludeStoredApp)
        let sharedItems = storedItems(for: sharedEntries)
        let searchOnlyEntries = (collectionApps[searchOnlyKey] ?? [])
            .filter(shouldIncludeStoredApp)
        let searchOnlyItems = storedItems(for: searchOnlyEntries).map { item in
            var prepared = item
            prepared.collectionRole = .searchOnly
            return prepared
        }
        let globalCollectionKeys = Set([quickAccessKey, searchOnlyKey])
        let globallyAssignedIDs = Set(collectionApps.flatMap { item in
            globalCollectionKeys.contains(item.key) || validCollectionIDs.contains(item.key) ?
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
                .filter(shouldIncludeStoredApp)
            var itemsByKey = itemsByDedupeKey(for: collectionEntries)
            if everywhereMode == .mergedIntoCollections {
                insertEverywhereMirrors(sharedEntries, into: &itemsByKey)
            }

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

        return SwitcherCollectionModel(
            rows: rows,
            everywhereItems: sharedItems,
            searchOnlyItems: searchOnlyItems
        )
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
            insertItem(storedItem(for: entry), into: &itemsByKey)
        }
        return itemsByKey
    }

    private func insertEverywhereMirrors(
        _ entries: [SwitcherKnownApp],
        into itemsByKey: inout [String: SwitcherItem]
    ) {
        for entry in entries {
            var item = storedItem(for: entry)
            guard itemsByKey[item.dedupeKey] == nil else {
                continue
            }
            item.collectionRole = .everywhereMirror
            itemsByKey[item.dedupeKey] = item
        }
    }

    private func storedItem(for entry: SwitcherKnownApp) -> SwitcherItem {
        var item = itemForStoredApp(entry, runningItem(forStoredID: entry.id))
        item.isAssignedToAllDesktops = allDesktopsAppIDs.contains(entry.id)
        return item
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
        storedIDs.contains { storedID in
            runningItem(forStoredID: storedID)?.id == candidate.id
        }
    }

    private func runningItem(forStoredID storedID: String) -> SwitcherModelRunningItem? {
        return SwitcherIdentityMatcher.uniqueMatch(
            for: identityQueryForStoredID(storedID),
            in: runningItems,
            id: \.id,
            aliases: \.aliases
        )
    }
}
