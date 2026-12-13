import Foundation

struct SwitcherDisplaySpaceTarget: Equatable {
    var displayID: String
    var managedDisplayID: String?
    var expectedSpaceID: SpaceID?
}

struct SwitcherSpaceTransitionPlan: Equatable {
    var displayIDsToSwitch: Set<String>
    var selectedWindowDisplayIDs: Set<String>
    var movementBudgetConsumedDisplayIDs: Set<String>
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

    static func oneShotPlan(
        targets: [SwitcherDisplaySpaceTarget],
        activeSpacesBeforeActivation: [String: SpaceID]?,
        activeSpacesAfterActivation: [String: SpaceID],
        selectedWindowSpaceIDs: Set<SpaceID>,
        focusedWindowDisplayID: String?
    ) -> SwitcherSpaceTransitionPlan {
        let mismatchedDisplayIDs = mismatchedDisplayIDs(
            targets: targets,
            activeSpaces: activeSpacesAfterActivation
        )
        let movedDisplayIDs = Set(targets.compactMap { target -> String? in
            guard let managedDisplayID = target.managedDisplayID,
                  let previousSpaceID = activeSpacesBeforeActivation?[managedDisplayID],
                  let activeSpaceID = activeSpacesAfterActivation[managedDisplayID],
                  previousSpaceID != activeSpaceID else {
                return nil
            }
            return target.displayID
        })
        let displaysShowingSelectedWindows = Set(targets.compactMap { target -> String? in
            guard mismatchedDisplayIDs.contains(target.displayID),
                  let managedDisplayID = target.managedDisplayID,
                  let activeSpaceID = activeSpacesAfterActivation[managedDisplayID],
                  selectedWindowSpaceIDs.contains(activeSpaceID) else {
                return nil
            }
            return target.displayID
        })
        var selectedWindowDisplayIDs = Set<String>()
        if let focusedWindowDisplayID,
           mismatchedDisplayIDs.contains(focusedWindowDisplayID) {
            selectedWindowDisplayIDs.insert(focusedWindowDisplayID)
        }

        if selectedWindowDisplayIDs.isEmpty && focusedWindowDisplayID == nil {
            selectedWindowDisplayIDs = mismatchedDisplayIDs.intersection(movedDisplayIDs)
        }
        if selectedWindowDisplayIDs.isEmpty && focusedWindowDisplayID == nil {
            selectedWindowDisplayIDs = displaysShowingSelectedWindows
        }

        let consumedDisplayIDs = mismatchedDisplayIDs
            .intersection(movedDisplayIDs)
            .subtracting(selectedWindowDisplayIDs)
        return SwitcherSpaceTransitionPlan(
            displayIDsToSwitch: mismatchedDisplayIDs
                .subtracting(selectedWindowDisplayIDs)
                .subtracting(consumedDisplayIDs),
            selectedWindowDisplayIDs: selectedWindowDisplayIDs,
            movementBudgetConsumedDisplayIDs: consumedDisplayIDs
        )
    }
}
