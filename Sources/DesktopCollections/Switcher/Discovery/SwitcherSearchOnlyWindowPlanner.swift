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
