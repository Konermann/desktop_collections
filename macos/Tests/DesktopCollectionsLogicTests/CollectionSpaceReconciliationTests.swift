import Foundation

func testCollectionSpaceReconciliationPlanning() throws {
    let additions = CollectionSpaceReconciliationPlan.make(
        userSpaceIDs: [10, 20],
        activeSpaceID: 10,
        targetCount: 4,
        preferredRemovalIndex: nil
    )
    try expect(additions.additionsNeeded == 2, "short displays should add enough Spaces to reach the collection count")
    try expect(additions.removalSpaceIDs.isEmpty, "an addition plan should not remove Spaces")

    let preferredRemoval = CollectionSpaceReconciliationPlan.make(
        userSpaceIDs: [10, 20, 30, 40],
        activeSpaceID: 10,
        targetCount: 3,
        preferredRemovalIndex: 1
    )
    try expect(preferredRemoval.removalSpaceIDs == [20], "deleting a collection should prefer its matching local Space")

    let activePreferredRemoval = CollectionSpaceReconciliationPlan.make(
        userSpaceIDs: [10, 20, 30, 40],
        activeSpaceID: 20,
        targetCount: 2,
        preferredRemovalIndex: 1
    )
    try expect(activePreferredRemoval.removalSpaceIDs == [40, 30], "active Spaces must never be selected for removal")

    let unchanged = CollectionSpaceReconciliationPlan.make(
        userSpaceIDs: [10, 20, 30],
        activeSpaceID: 10,
        targetCount: 3,
        preferredRemovalIndex: nil
    )
    try expect(unchanged == CollectionSpaceReconciliationPlan(additionsNeeded: 0, removalSpaceIDs: []), "matching counts should not mutate Spaces")
}
