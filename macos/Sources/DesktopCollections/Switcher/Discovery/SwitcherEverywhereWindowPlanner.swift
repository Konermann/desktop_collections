import Foundation

struct SwitcherEverywhereWindowPlan {
    var rows: [SwitcherCollectionRow]
    var everywhereItems: [SwitcherItem]
}

enum SwitcherEverywhereWindowPlanner {
    static func plan(
        rows: [SwitcherCollectionRow],
        everywhereItems: [SwitcherItem],
        windowPerCollectionItemKeys: Set<String>,
        openWindowItemKeys: Set<String>,
        windowSpaceIDsByItemKey: [String: Set<SpaceID>],
        targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>],
        sortItems: (SwitcherItem, SwitcherItem) -> Bool
    ) -> SwitcherEverywhereWindowPlan {
        var everywhereKeys: Set<String> = []
        everywhereKeys.reserveCapacity(everywhereItems.count)
        let sortedEverywhereItems = everywhereItems.map { item -> SwitcherItem in
            everywhereKeys.insert(item.dedupeKey)
            return preparedEverywhereItem(item, openWindowItemKeys: openWindowItemKeys)
        }.sorted(by: sortItems)

        let windowPerCollectionEverywhereItems = sortedEverywhereItems.filter {
            windowPerCollectionItemKeys.contains($0.dedupeKey)
        }

        let plannedRows = rows.map { originalRow -> SwitcherCollectionRow in
            var row = originalRow
            if row.isEverywhereRow {
                row.items = sortedEverywhereItems
                return row
            }

            row.items.removeAll { item in
                item.collectionRole == .everywhereWindow ||
                    (item.collectionRole == .everywhereMirror &&
                        everywhereKeys.contains(item.dedupeKey) &&
                        windowPerCollectionItemKeys.contains(item.dedupeKey))
            }

            if !everywhereKeys.isEmpty {
                for index in row.items.indices {
                    if everywhereKeys.contains(row.items[index].dedupeKey) {
                        row.items[index].showsEverywhereOpenWindowAccent =
                            openWindowItemKeys.contains(row.items[index].dedupeKey)
                    }
                }
            }

            guard !windowPerCollectionEverywhereItems.isEmpty,
                  let targetSpaceIDs = targetSpaceIDsByConfigurationID[row.configuration.id],
                  !targetSpaceIDs.isEmpty else {
                return row
            }

            var existingKeys: Set<String> = []
            existingKeys.reserveCapacity(row.items.count)
            for item in row.items {
                existingKeys.insert(item.dedupeKey)
            }

            var addedAny = false
            for item in windowPerCollectionEverywhereItems {
                let key = item.dedupeKey
                guard !existingKeys.contains(key),
                      let windowSpaceIDs = windowSpaceIDsByItemKey[key],
                      !windowSpaceIDs.isDisjoint(with: targetSpaceIDs) else {
                    continue
                }
                var addition = item
                addition.collectionRole = .everywhereWindow
                row.items.append(addition)
                existingKeys.insert(key)
                addedAny = true
            }
            if addedAny {
                row.items.sort(by: sortItems)
            }
            return row
        }

        return SwitcherEverywhereWindowPlan(
            rows: plannedRows,
            everywhereItems: sortedEverywhereItems
        )
    }

    private static func preparedEverywhereItem(
        _ item: SwitcherItem,
        openWindowItemKeys: Set<String>
    ) -> SwitcherItem {
        var prepared = item
        prepared.showsEverywhereOpenWindowAccent = openWindowItemKeys.contains(item.dedupeKey)
        return prepared
    }
}
