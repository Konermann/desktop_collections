import Foundation

struct SwitcherUnexpectedSpaceDescriptor {
    var displayID: String
    var label: String
    var order: Int
}

enum SwitcherUnexpectedItemPlanner {
    static func addingUnexpectedItems(
        to rows: [SwitcherCollectionRow],
        candidates: [SwitcherItem],
        everywhereItemKeys: Set<String>,
        spaceIDsByItemKey: [String: Set<SpaceID>],
        targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>],
        spaceDescriptorsBySpaceID: [SpaceID: SwitcherUnexpectedSpaceDescriptor],
        sortItems: (SwitcherItem, SwitcherItem) -> Bool
    ) -> [SwitcherCollectionRow] {
        var candidateByKey: [String: SwitcherItem] = [:]
        for candidate in candidates where candidate.collectionRole != .searchOnly {
            candidateByKey[candidate.dedupeKey] = candidate
        }
        let assignedTargetSpaceIDsByItemKey = assignedTargetSpaceIDs(
            rows: rows,
            targetSpaceIDsByConfigurationID: targetSpaceIDsByConfigurationID
        )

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
                    unexpectedItem.unexpectedTargetLabels = suggestedTargetLabels(
                        presentSpaceIDs: spaceIDsByItemKey[item.dedupeKey] ?? [],
                        currentCollectionSpaceIDs: targetSpaceIDs,
                        assignedTargetSpaceIDs: assignedTargetSpaceIDsByItemKey[item.dedupeKey] ?? [],
                        spaceDescriptorsBySpaceID: spaceDescriptorsBySpaceID
                    )
                    return unexpectedItem
                }
                .sorted(by: sortItems)

            row.items.append(contentsOf: unexpectedItems)
            return row
        }
    }

    private static func assignedTargetSpaceIDs(
        rows: [SwitcherCollectionRow],
        targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>]
    ) -> [String: Set<SpaceID>] {
        var result: [String: Set<SpaceID>] = [:]
        for row in rows where !row.isEverywhereRow {
            let targetSpaceIDs = targetSpaceIDsByConfigurationID[row.configuration.id] ?? []
            for item in row.items where item.collectionRole == .assigned {
                result[item.dedupeKey, default: []].formUnion(targetSpaceIDs)
            }
        }
        return result
    }

    private static func suggestedTargetLabels(
        presentSpaceIDs: Set<SpaceID>,
        currentCollectionSpaceIDs: Set<SpaceID>,
        assignedTargetSpaceIDs: Set<SpaceID>,
        spaceDescriptorsBySpaceID: [SpaceID: SwitcherUnexpectedSpaceDescriptor]
    ) -> [String] {
        let unexpectedCurrentSpaceIDs = presentSpaceIDs.intersection(currentCollectionSpaceIDs)
        let relevantDisplayIDs = Set(unexpectedCurrentSpaceIDs.compactMap {
            spaceDescriptorsBySpaceID[$0]?.displayID
        })

        return assignedTargetSpaceIDs
            .filter { targetSpaceID in
                guard !currentCollectionSpaceIDs.contains(targetSpaceID),
                      let descriptor = spaceDescriptorsBySpaceID[targetSpaceID] else {
                    return false
                }
                return relevantDisplayIDs.contains(descriptor.displayID)
            }
            .compactMap { spaceID in
                spaceDescriptorsBySpaceID[spaceID].map { (spaceID, $0) }
            }
            .sorted { lhs, rhs in
                if lhs.1.order != rhs.1.order {
                    return lhs.1.order < rhs.1.order
                }
                return lhs.0 < rhs.0
            }
            .map { $0.1.label }
    }
}
