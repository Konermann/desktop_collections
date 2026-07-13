import Foundation

struct SwitcherDisplaySpaceTarget: Equatable {
    var displayID: String
    var managedDisplayID: String?
    var expectedSpaceID: SpaceID?
}

enum SwitcherSpaceTransitionPolicy {
    static func mismatchedDisplayIDs(
        targets: [SwitcherDisplaySpaceTarget],
        activeSpaces: [String: SpaceID]
    ) -> Set<String> {
        Set(targets.compactMap { target in
            guard let managedDisplayID = target.managedDisplayID,
                  let expectedSpaceID = target.expectedSpaceID,
                  activeSpaces[managedDisplayID] == expectedSpaceID else {
                return target.displayID
            }
            return nil
        })
    }
}
