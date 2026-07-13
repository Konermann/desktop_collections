import Foundation

struct SwitcherDisplaySpaceTarget: Equatable {
    var displayID: String
    var managedDisplayID: String?
    var expectedSpaceID: SpaceID?
}

enum SwitcherSpaceTransitionPolicy {
    static func mismatchedDisplayIDs(
        targets: [SwitcherDisplaySpaceTarget],
        activeSpaces: [String: SpaceID],
        excluding excludedDisplayIDs: Set<String> = []
    ) -> Set<String> {
        Set(targets.compactMap { target in
            guard !excludedDisplayIDs.contains(target.displayID) else {
                return nil
            }
            guard let managedDisplayID = target.managedDisplayID,
                  let expectedSpaceID = target.expectedSpaceID,
                  activeSpaces[managedDisplayID] == expectedSpaceID else {
                return target.displayID
            }
            return nil
        })
    }

    static func displayIDsShowingSelectedWindowOnWrongSpace(
        targets: [SwitcherDisplaySpaceTarget],
        activeSpacesBeforeActivation: [String: SpaceID]?,
        activeSpacesAfterActivation: [String: SpaceID],
        selectedWindowSpaceIDs: Set<SpaceID>
    ) -> Set<String> {
        Set(targets.compactMap { target in
            guard let managedDisplayID = target.managedDisplayID,
                  let expectedSpaceID = target.expectedSpaceID,
                  let activeSpaceID = activeSpacesAfterActivation[managedDisplayID],
                  activeSpaceID != expectedSpaceID else {
                return nil
            }

            let showsSelectedWindow = selectedWindowSpaceIDs.contains(activeSpaceID)
            let changedDuringActivation = activeSpacesBeforeActivation?[managedDisplayID]
                .map { $0 != activeSpaceID } ?? false
            return showsSelectedWindow || changedDuringActivation ? target.displayID : nil
        })
    }
}
