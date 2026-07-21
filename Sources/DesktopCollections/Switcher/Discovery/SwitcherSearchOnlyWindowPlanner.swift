import Foundation

enum SwitcherSearchOnlyWindowPlanner {
    static func configurationIDs(
        containingAny openWindowSpaceIDs: Set<SpaceID>,
        targetSpaceIDsByConfigurationID: [UUID: Set<SpaceID>]
    ) -> Set<UUID> {
        Set(targetSpaceIDsByConfigurationID.compactMap { configurationID, targetSpaceIDs in
            openWindowSpaceIDs.isDisjoint(with: targetSpaceIDs) ? nil : configurationID
        })
    }
}
