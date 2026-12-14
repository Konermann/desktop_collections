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
                unexpectedItem.unexpectedTargetLabels = suggestedTargetLabels(
                    presentSpaceIDs: spaceIDsByItemKey[key] ?? [],
                    currentCollectionSpaceIDs: targetSpaceIDs,
                    assignedTargetSpaceIDs: assignedTargetSpaceIDsByItemKey[key] ?? [],
                    spaceDescriptorsBySpaceID: spaceDescriptorsBySpaceID
                )
                unexpectedItems.append(unexpectedItem)
            }
            if unexpectedItems.count > 1 {
                unexpectedItems.sort(by: sortItems)
            }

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
            guard let targetSpaceIDs = targetSpaceIDsByConfigurationID[row.configuration.id],
                  !targetSpaceIDs.isEmpty else {
                continue
            }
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
        var relevantDisplayIDs: Set<String> = []
        for spaceID in presentSpaceIDs where currentCollectionSpaceIDs.contains(spaceID) {
            if let displayID = spaceDescriptorsBySpaceID[spaceID]?.displayID {
                relevantDisplayIDs.insert(displayID)
            }
        }
        guard !relevantDisplayIDs.isEmpty else {
            return []
        }

        var descriptors: [(SpaceID, SwitcherUnexpectedSpaceDescriptor)] = []
        for targetSpaceID in assignedTargetSpaceIDs where !currentCollectionSpaceIDs.contains(targetSpaceID) {
            if let descriptor = spaceDescriptorsBySpaceID[targetSpaceID],
               relevantDisplayIDs.contains(descriptor.displayID) {
                descriptors.append((targetSpaceID, descriptor))
            }
        }
        descriptors.sort { lhs, rhs in
            if lhs.1.order != rhs.1.order {
                return lhs.1.order < rhs.1.order
            }
            return lhs.0 < rhs.0
        }
        return descriptors.map { $0.1.label }
    }
}
