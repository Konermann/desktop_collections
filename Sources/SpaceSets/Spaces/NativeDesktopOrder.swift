import Foundation

enum NativeDesktopOrder {
    static func displays(
        _ displays: [DisplayInfo],
        managedIdentifierByDisplayID: [String: String],
        orderedManagedIdentifiers: [String]
    ) -> [DisplayInfo] {
        var rankByManagedIdentifier: [String: Int] = [:]
        for (index, identifier) in orderedManagedIdentifiers.enumerated()
            where rankByManagedIdentifier[identifier] == nil {
            rankByManagedIdentifier[identifier] = index
        }

        return displays.enumerated()
            .sorted { lhs, rhs in
                let lhsRank = managedIdentifierByDisplayID[lhs.element.id]
                    .flatMap { rankByManagedIdentifier[$0] } ?? Int.max
                let rhsRank = managedIdentifierByDisplayID[rhs.element.id]
                    .flatMap { rankByManagedIdentifier[$0] } ?? Int.max
                if lhsRank != rhsRank {
                    return lhsRank < rhsRank
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    @discardableResult
    static func realignGeneratedAssignments(
        _ settings: inout AppSettings,
        to nativeDisplayOrder: [DisplayInfo]
    ) -> Bool {
        guard !settings.configurations.isEmpty,
              !nativeDisplayOrder.isEmpty else {
            return false
        }

        let collectionCount = settings.configurations.count
        let assignedDisplayIDs = Set(settings.configurations[0].assignments.keys)
        guard !assignedDisplayIDs.isEmpty else {
            return false
        }
        guard settings.configurations.allSatisfy({
            Set($0.assignments.keys) == assignedDisplayIDs
        }) else {
            return false
        }

        var generatedRanks = Set<Int>()
        for displayID in assignedDisplayIDs {
            guard let firstNumber = settings.configurations[0].assignments[displayID] else {
                return false
            }
            let rank = (firstNumber - 1) / collectionCount
            guard rank >= 0,
                  rank < assignedDisplayIDs.count,
                  generatedRanks.insert(rank).inserted else {
                return false
            }
            for collectionIndex in settings.configurations.indices {
                let expected = SettingsStore.defaultDesktopNumber(
                    displayIndex: rank,
                    collectionIndex: collectionIndex,
                    collectionCount: collectionCount
                )
                guard settings.configurations[collectionIndex].assignments[displayID] == expected else {
                    return false
                }
            }
        }

        let targetAssignments = settings.configurations.indices.map { index in
            SettingsStore.defaultAssignments(
                displays: nativeDisplayOrder,
                collectionIndex: index,
                collectionCount: collectionCount
            )
        }
        guard settings.configurations.indices.contains(where: {
            settings.configurations[$0].assignments != targetAssignments[$0]
        }) else {
            return false
        }

        for index in settings.configurations.indices {
            settings.configurations[index].assignments = targetAssignments[index]
        }
        return true
    }
}
