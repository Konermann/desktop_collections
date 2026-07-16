import Foundation

struct CollectionSpaceReconciliationPlan: Equatable {
    let additionsNeeded: Int
    let removalSpaceIDs: [SpaceID]

    static func make(
        userSpaceIDs: [SpaceID],
        activeSpaceID: SpaceID?,
        targetCount: Int,
        preferredRemovalIndex: Int?
    ) -> CollectionSpaceReconciliationPlan {
        let targetCount = max(targetCount, 1)
        if userSpaceIDs.count < targetCount {
            return CollectionSpaceReconciliationPlan(
                additionsNeeded: targetCount - userSpaceIDs.count,
                removalSpaceIDs: []
            )
        }

        let removalCount = max(userSpaceIDs.count - targetCount, 0)
        guard removalCount > 0 else {
            return CollectionSpaceReconciliationPlan(additionsNeeded: 0, removalSpaceIDs: [])
        }

        var candidates: [SpaceID] = []
        if let preferredRemovalIndex,
           userSpaceIDs.indices.contains(preferredRemovalIndex) {
            let preferredSpaceID = userSpaceIDs[preferredRemovalIndex]
            if preferredSpaceID != activeSpaceID {
                candidates.append(preferredSpaceID)
            }
        }

        for spaceID in userSpaceIDs.reversed()
            where spaceID != activeSpaceID && !candidates.contains(spaceID) {
            candidates.append(spaceID)
        }

        return CollectionSpaceReconciliationPlan(
            additionsNeeded: 0,
            removalSpaceIDs: Array(candidates.prefix(removalCount))
        )
    }
}
