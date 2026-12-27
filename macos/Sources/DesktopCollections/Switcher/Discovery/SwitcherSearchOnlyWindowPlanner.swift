import Foundation

enum SwitcherSearchOnlyWindowPlanner {
    static func addingOpenItems(
        to rows: [SwitcherCollectionRow],
        searchOnlyItems: [SwitcherItem],
        sortItems: (SwitcherItem, SwitcherItem) -> Bool
    ) -> [SwitcherCollectionRow] {
        rows.map { originalRow in
            var row = originalRow
            row.items.removeAll { $0.collectionRole == .searchOnly }
            guard !row.isEverywhereRow else {
                return row
            }

            let existingKeys = Set(row.items.map(\.dedupeKey))
            let additions = searchOnlyItems.filter { item in
                item.openWindowConfigurationIDs.contains(row.configuration.id) &&
                    !existingKeys.contains(item.dedupeKey)
            }
            row.items.append(contentsOf: additions)
            row.items.sort(by: sortItems)
            return row
        }
    }

    static func configurationIDs(
        containingAny openWindowSpaceIDs: Set<SpaceID>,
        targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>]
    ) -> Set<UUID> {
        Set(targetSpaceIDsByConfigurationID.compactMap { configurationID, targetSpaceIDs in
            openWindowSpaceIDs.isDisjoint(with: targetSpaceIDs) ? nil : configurationID
        })
    }

    static func targetConfigurationID(
        for openWindowConfigurationIDs: Set<UUID>,
        currentConfigurationID: UUID,
        orderedConfigurationIDs: [UUID]
    ) -> UUID? {
        openWindowConfigurationIDs.contains(currentConfigurationID) ? nil :
            orderedConfigurationIDs.first(where: openWindowConfigurationIDs.contains)
    }
}
