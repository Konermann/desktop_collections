import Foundation

enum SwitcherUnexpectedItemPlanner {
    static func addingUnexpectedItems(
        to rows: [SwitcherCollectionRow],
        candidates: [SwitcherItem],
        everywhereItemKeys: Set<String>,
        spaceIDsByItemKey: [String: Set<SpaceID>],
        targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>],
        sortItems: (SwitcherItem, SwitcherItem) -> Bool
    ) -> [SwitcherCollectionRow] {
        var candidateByKey: [String: SwitcherItem] = [:]
        for candidate in candidates {
            candidateByKey[candidate.dedupeKey] = candidate
        }

        return rows.map { originalRow in
            var row = originalRow
            row.items.removeAll { $0.collectionRole == .unexpectedlyPresent }
            guard !row.isEverywhereRow,
                  let targetSpaceIDs = targetSpaceIDsByConfigurationID[row.configuration.id],
                  !targetSpaceIDs.isEmpty else {
                return row
            }

            let assignedKeys = Set(row.items.map(\.dedupeKey))
            let unexpectedItems = candidateByKey
                .filter { key, _ in
                    guard !assignedKeys.contains(key),
                          !everywhereItemKeys.contains(key),
                          let itemSpaceIDs = spaceIDsByItemKey[key] else {
                        return false
                    }
                    return !itemSpaceIDs.isDisjoint(with: targetSpaceIDs)
                }
                .map { _, item -> SwitcherItem in
                    var unexpectedItem = item
                    unexpectedItem.collectionRole = .unexpectedlyPresent
                    return unexpectedItem
                }
                .sorted(by: sortItems)

            row.items.append(contentsOf: unexpectedItems)
            return row
        }
    }
}
