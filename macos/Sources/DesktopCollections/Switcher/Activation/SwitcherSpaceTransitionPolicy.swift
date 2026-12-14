import Foundation

enum SwitcherSpaceTransitionOrder: Equatable {
    case activateThenRepairDisplays
    case switchCollectionThenActivate
}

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
    static func transitionOrder(
        isAssignedToAllDesktops: Bool,
        isEverywhereApp: Bool,
        hasTargetFullscreenSpace: Bool = false
    ) -> SwitcherSpaceTransitionOrder {
        if hasTargetFullscreenSpace {
            return .activateThenRepairDisplays
        }
        return (isAssignedToAllDesktops || isEverywhereApp)
            ? .switchCollectionThenActivate
            : .activateThenRepairDisplays
    }

    static func collectionFirstPlan(
        targets: [SwitcherDisplaySpaceTarget],
        activeSpaces: [String: SpaceID]?
    ) -> SwitcherSpaceTransitionPlan {
        let displayIDsToSwitch: Set<String>
        if let activeSpaces {
            displayIDsToSwitch = mismatchedDisplayIDs(
                targets: targets,
                activeSpaces: activeSpaces
            )
        } else {
            displayIDsToSwitch = Set(targets.map(\.displayID))
        }
        return SwitcherSpaceTransitionPlan(
            displayIDsToSwitch: displayIDsToSwitch,
            selectedWindowDisplayIDs: [],
            movementBudgetConsumedDisplayIDs: []
        )
    }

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
        focusedWindowDisplayID: String?,
        focusedWindowSpaceIDs: Set<SpaceID>? = nil,
        treatsWindowAsPresentOnAllDesktops: Bool = false,
        targetFullscreenSpaceIDByDisplayID: [String: SpaceID] = [:]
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
        let focusedWindowAlreadyOnExpectedSpace: Bool
        if let focusedWindowDisplayID,
           let focusedWindowSpaceIDs,
           let expectedSpaceID = targets.first(where: { $0.displayID == focusedWindowDisplayID })?.expectedSpaceID {
            focusedWindowAlreadyOnExpectedSpace = focusedWindowSpaceIDs.contains(expectedSpaceID)
        } else {
            focusedWindowAlreadyOnExpectedSpace = false
        }
        var selectedWindowDisplayIDs = Set<String>()
        if !treatsWindowAsPresentOnAllDesktops,
           !focusedWindowAlreadyOnExpectedSpace,
           let focusedWindowDisplayID,
           mismatchedDisplayIDs.contains(focusedWindowDisplayID) {
            selectedWindowDisplayIDs.insert(focusedWindowDisplayID)
        }

        // Preserve any display hosting the target app's fullscreen Space so we never
        // override a fullscreen switch back onto the collection's regular desktop.
        for target in targets where targetFullscreenSpaceIDByDisplayID[target.displayID] != nil {
            selectedWindowDisplayIDs.insert(target.displayID)
        }

        if !treatsWindowAsPresentOnAllDesktops && selectedWindowDisplayIDs.isEmpty && focusedWindowDisplayID == nil {
            selectedWindowDisplayIDs = mismatchedDisplayIDs.intersection(movedDisplayIDs)
        }
        if !treatsWindowAsPresentOnAllDesktops && selectedWindowDisplayIDs.isEmpty && focusedWindowDisplayID == nil {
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
