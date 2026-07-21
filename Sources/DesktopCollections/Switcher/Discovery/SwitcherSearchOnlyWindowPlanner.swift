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

    static func targetConfigurationID(
        for openWindowConfigurationIDs: Set<UUID>,
        currentConfigurationID: UUID,
        orderedConfigurationIDs: [UUID]
    ) -> UUID? {
        guard !openWindowConfigurationIDs.contains(currentConfigurationID) else {
            return nil
        }
        return orderedConfigurationIDs.first(where: openWindowConfigurationIDs.contains)
    }
}
