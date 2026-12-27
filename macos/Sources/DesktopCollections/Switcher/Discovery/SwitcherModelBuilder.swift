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
    var unsortedItems: [SwitcherItem] = []

    var allItems: [SwitcherItem] {
        rows.flatMap(\.items) + everywhereItems + searchOnlyItems + unsortedItems
    }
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
    var everywhereConfiguration: DesktopConfiguration
    var itemForStoredApp: (SwitcherKnownApp, SwitcherModelRunningItem?) -> SwitcherItem
    var sortItems: (SwitcherItem, SwitcherItem) -> Bool
    var identityQueryForStoredID: (String) -> SwitcherIdentityQuery = {
        SwitcherIdentityQuery(directIdentifiers: [$0], aliasIdentifiers: [$0])
    }

    func buildModel() -> SwitcherCollectionModel {
        let validCollectionIDs = Set(configurations.map { $0.id.uuidString })
        let globalCollectionKeys = Set([quickAccessKey, searchOnlyKey])
        let globallyAssignedIDs = Set(collectionApps.flatMap { item in
            globalCollectionKeys.contains(item.key) || validCollectionIDs.contains(item.key) ?
                item.value.map(\.id) :
                []
        })
        let runningItemsByStoredID = resolvedRunningItemsByStoredID(globallyAssignedIDs)
        let assignedRunningItemIDs = Set(runningItemsByStoredID.values.map(\.id))
        let sharedEntries = (collectionApps[quickAccessKey] ?? [])
            .filter(shouldIncludeStoredApp)
        let sharedResolvedItems = sharedEntries.map { entry in
            storedItem(for: entry, runningItemsByStoredID: runningItemsByStoredID)
        }
        var sharedItemsByKey: [String: SwitcherItem] = [:]
        sharedItemsByKey.reserveCapacity(sharedResolvedItems.count)
        for item in sharedResolvedItems {
            insertItem(item, into: &sharedItemsByKey)
        }
        let sharedItems = sortedItems(from: sharedItemsByKey)
        let searchOnlyEntries = (collectionApps[searchOnlyKey] ?? [])
            .filter(shouldIncludeStoredApp)
        let searchOnlyItems = storedItems(
            for: searchOnlyEntries,
            runningItemsByStoredID: runningItemsByStoredID
        ).map { item in
            var prepared = item
            prepared.collectionRole = .searchOnly
            return prepared
        }
        var unsortedItemsByKey: [String: SwitcherItem] = [:]
        for runningItem in runningItems where !assignedRunningItemIDs.contains(runningItem.id) {
            var item = runningItem.item
            item.collectionRole = .unsorted
            insertItem(item, into: &unsortedItemsByKey)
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
            var itemsByKey = itemsByDedupeKey(
                for: collectionEntries,
                runningItemsByStoredID: runningItemsByStoredID
            )
            if everywhereMode == .mergedIntoCollections {
                insertEverywhereMirrors(
                    sharedResolvedItems,
                    into: &itemsByKey
                )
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
            searchOnlyItems: searchOnlyItems,
            unsortedItems: sortedItems(from: unsortedItemsByKey)
        )
    }

    private func shouldIncludeStoredApp(_ entry: SwitcherKnownApp) -> Bool {
        includeBlocked || !blockedIDs.contains(entry.id)
    }

    private func storedItems(
        for entries: [SwitcherKnownApp],
        runningItemsByStoredID: [String: SwitcherModelRunningItem]
    ) -> [SwitcherItem] {
        sortedItems(from: itemsByDedupeKey(
            for: entries,
            runningItemsByStoredID: runningItemsByStoredID
        ))
    }

    private func itemsByDedupeKey(
        for entries: [SwitcherKnownApp],
        runningItemsByStoredID: [String: SwitcherModelRunningItem]
    ) -> [String: SwitcherItem] {
        var itemsByKey: [String: SwitcherItem] = [:]
        for entry in entries {
            insertItem(
                storedItem(for: entry, runningItemsByStoredID: runningItemsByStoredID),
                into: &itemsByKey
            )
        }
        return itemsByKey
    }

    private func insertEverywhereMirrors(
        _ resolvedItems: [SwitcherItem],
        into itemsByKey: inout [String: SwitcherItem]
    ) {
        for baseItem in resolvedItems {
            guard itemsByKey[baseItem.dedupeKey] == nil else {
                continue
            }
            var item = baseItem
            item.collectionRole = .everywhereMirror
            itemsByKey[item.dedupeKey] = item
        }
    }

    private func storedItem(
        for entry: SwitcherKnownApp,
        runningItemsByStoredID: [String: SwitcherModelRunningItem]
    ) -> SwitcherItem {
        itemForStoredApp(entry, runningItemsByStoredID[entry.id])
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

    private func resolvedRunningItemsByStoredID(
        _ storedIDs: Set<String>
    ) -> [String: SwitcherModelRunningItem] {
        guard !storedIDs.isEmpty, !runningItems.isEmpty else {
            return [:]
        }
        let index = SwitcherIdentityIndex(
            candidates: runningItems,
            id: \.id,
            aliases: \.aliases
        )
        var result: [String: SwitcherModelRunningItem] = [:]
        result.reserveCapacity(storedIDs.count)
        for storedID in storedIDs {
            if let matched = index.uniqueMatch(for: identityQueryForStoredID(storedID)) {
                result[storedID] = matched
            }
        }
        return result
    }
}
