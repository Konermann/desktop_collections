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
        candidateByKey.reserveCapacity(candidates.count)
        for candidate in candidates where candidate.collectionRole != .searchOnly {
            let key = candidate.dedupeKey
            if !everywhereItemKeys.contains(key) {
                candidateByKey[key] = candidate
            }
        }

        var candidateKeysBySpaceID: [SpaceID: [String]] = [:]
        for (key, _) in candidateByKey {
            guard let itemSpaceIDs = spaceIDsByItemKey[key] else {
                continue
            }
            for spaceID in itemSpaceIDs {
                candidateKeysBySpaceID[spaceID, default: []].append(key)
            }
        }

        let homeCollections = homeCollectionsByItemKey(in: rows)

        return rows.map { originalRow in
            var row = originalRow
            row.items.removeAll { $0.collectionRole == .unexpectedlyPresent }
            guard !row.isEverywhereRow,
                  let targetSpaceIDs = targetSpaceIDsByConfigurationID[row.configuration.id],
                  !targetSpaceIDs.isEmpty else {
                return row
            }

            var assignedKeys: Set<String> = []
            assignedKeys.reserveCapacity(row.items.count)
            for item in row.items {
                assignedKeys.insert(item.dedupeKey)
            }

            var matchedKeys: Set<String> = []
            for targetSpaceID in targetSpaceIDs {
                guard let keysOnSpace = candidateKeysBySpaceID[targetSpaceID] else {
                    continue
                }
                for key in keysOnSpace where !assignedKeys.contains(key) {
                    matchedKeys.insert(key)
                }
            }

            guard !matchedKeys.isEmpty else {
                return row
            }

            var unexpectedItems: [SwitcherItem] = []
            unexpectedItems.reserveCapacity(matchedKeys.count)
            for key in matchedKeys {
                guard var unexpectedItem = candidateByKey[key] else {
                    continue
                }
                unexpectedItem.collectionRole = .unexpectedlyPresent
                unexpectedItem.homeCollections = homeCollections[key] ?? []
                unexpectedItems.append(unexpectedItem)
            }
            if unexpectedItems.count > 1 {
                unexpectedItems.sort(by: sortItems)
            }

            row.items.append(contentsOf: unexpectedItems)
            return row
        }
    }

    private static func homeCollectionsByItemKey(in rows: [SwitcherCollectionRow]) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for row in rows where !row.isEverywhereRow {
            for item in row.items where item.collectionRole == .assigned && !item.hasNoPlace {
                result[item.dedupeKey, default: []].append(row.configuration.name)
            }
        }
        return result
    }
}
