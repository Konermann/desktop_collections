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
        let everywhereKeys = Set(everywhereItems.map(\.dedupeKey))
        let preparedEverywhereItems = everywhereItems.map { item in
            preparedEverywhereItem(
                item,
                windowPerCollectionItemKeys: windowPerCollectionItemKeys,
                openWindowItemKeys: openWindowItemKeys
            )
        }

        let plannedRows = rows.map { originalRow -> SwitcherCollectionRow in
            var row = originalRow
            if row.isEverywhereRow {
                row.items = preparedEverywhereItems.sorted(by: sortItems)
                return row
            }

            row.items.removeAll { item in
                item.collectionRole == .everywhereWindow ||
                    (item.collectionRole == .everywhereMirror &&
                        everywhereKeys.contains(item.dedupeKey) &&
                        windowPerCollectionItemKeys.contains(item.dedupeKey))
            }
            row.items = row.items.map { item in
                guard everywhereKeys.contains(item.dedupeKey) else {
                    return item
                }
                return preparedEverywhereItem(
                    item,
                    windowPerCollectionItemKeys: windowPerCollectionItemKeys,
                    openWindowItemKeys: openWindowItemKeys
                )
            }

            let targetSpaceIDs = targetSpaceIDsByConfigurationID[row.configuration.id] ?? []
            let additions = preparedEverywhereItems.compactMap { item -> SwitcherItem? in
                let key = item.dedupeKey
                guard windowPerCollectionItemKeys.contains(key),
                      !row.items.contains(where: { $0.dedupeKey == key }),
                      let windowSpaceIDs = windowSpaceIDsByItemKey[key],
                      !windowSpaceIDs.isDisjoint(with: targetSpaceIDs) else {
                    return nil
                }
                var addition = item
                addition.collectionRole = .everywhereWindow
                return addition
            }
            row.items.append(contentsOf: additions)
            row.items.sort(by: sortItems)
            return row
        }

        return SwitcherEverywhereWindowPlan(
            rows: plannedRows,
            everywhereItems: preparedEverywhereItems.sorted(by: sortItems)
        )
    }

    private static func preparedEverywhereItem(
        _ item: SwitcherItem,
        windowPerCollectionItemKeys: Set<String>,
        openWindowItemKeys: Set<String>
    ) -> SwitcherItem {
        var prepared = item
        prepared.showsEverywhereOpenWindowAccent =
            !windowPerCollectionItemKeys.contains(item.dedupeKey) &&
            openWindowItemKeys.contains(item.dedupeKey)
        return prepared
    }
}
