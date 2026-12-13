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
                guard item.hasOpenNormalWindow,
                      !existingKeys.contains(item.dedupeKey) else {
                    return false
                }
                return item.isAssignedToAllDesktops ||
                    item.openWindowConfigurationIDs.contains(row.configuration.id)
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
        isAssignedToAllDesktops: Bool,
        currentConfigurationID: UUID,
        orderedConfigurationIDs: [UUID]
    ) -> UUID? {
        guard !isAssignedToAllDesktops,
              !openWindowConfigurationIDs.contains(currentConfigurationID) else {
            return nil
        }
        return orderedConfigurationIDs.first(where: openWindowConfigurationIDs.contains)
    }

    static func showsLocalOpenWindowAccent(
        openWindowConfigurationIDs: Set<UUID>,
        hasOpenNormalWindow: Bool,
        isAssignedToAllDesktops: Bool,
        currentConfigurationID: UUID
    ) -> Bool {
        openWindowConfigurationIDs.contains(currentConfigurationID) ||
            (isAssignedToAllDesktops && hasOpenNormalWindow)
    }
}
