import Foundation

struct SwitcherKnownWindows {
    var ids: Set<WindowID>
    var spaceIDs: Set<SpaceID>
    var spaceIDsByWindowID: [WindowID: Set<SpaceID>]
    var isComplete: Bool
}

enum SwitcherKnownWindowsBuilder {
    static func make(
        ids: Set<WindowID>,
        spaceIDsForWindowID: (WindowID) throws -> [SpaceID]
    ) -> SwitcherKnownWindows {
        var isComplete = true
        var spaceIDsByWindowID: [WindowID: Set<SpaceID>] = [:]
        for windowID in ids {
            do {
                spaceIDsByWindowID[windowID] = Set(try spaceIDsForWindowID(windowID))
            } catch {
                isComplete = false
                spaceIDsByWindowID[windowID] = []
            }
        }
        return SwitcherKnownWindows(
            ids: ids,
            spaceIDs: Set(spaceIDsByWindowID.values.flatMap { $0 }),
            spaceIDsByWindowID: spaceIDsByWindowID,
            isComplete: isComplete
        )
    }
}
