import AppKit
import Foundation

extension CollectionWindowController {
    func fullscreenDetails(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration
    ) -> (CollectionFullscreenTargetPlan, Bool) {
        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        let knownWindows = app.switcherCoordinator.placementService.knownWindows(
            for: application,
            context: context
        )
        let plan = CollectionWindowPolicy.fullscreenTargetPlan(
            displays: app.displays,
            configuration: configuration,
            desktopSpaceIDByDisplayID: app.desktopSpaceIDByDisplayID,
            knownWindows: knownWindows
        )
        let targetSpaces = Set(plan.fullscreenSpaceIDByDisplayID.values)
        let canActivateNatively = !targetSpaces.isEmpty &&
            !knownWindows.rawSpaceIDs.isEmpty &&
            knownWindows.rawSpaceIDs.isSubset(of: targetSpaces)
        return (plan, canActivateNatively)
    }

    func unreachedFullscreenSpaceIDs(
        for plan: CollectionWindowSwitcherPlan,
        activeSpaces: [String: SpaceID]? = nil
    ) -> [SpaceID] {
        let currentSpaces = activeSpaces ?? (try? app.spacesAPI.activeSpaces()) ?? [:]
        var result: [SpaceID] = []
        for display in app.displays {
            guard let targetFS = plan.targetFullscreenSpaceIDByDisplayID[display.id],
                  let managedID = app.managedDisplayIDByDisplayID[display.id],
                  currentSpaces[managedID] != targetFS else {
                continue
            }
            if !result.contains(targetFS) {
                result.append(targetFS)
            }
        }
        return result
    }

    func gotoFullscreenSpaces(_ spaceIDs: [SpaceID]) {
        guard !spaceIDs.isEmpty else {
            return
        }
        let spacesAPI = app.spacesAPI
        fullscreenSpaceQueue.async {
            for spaceID in spaceIDs {
                do {
                    try spacesAPI.gotoSpace(spaceID)
                } catch {
                    desktopCollectionsDebugLog(
                        "gotoSpace failed for fullscreen space=\(spaceID) error=\(error.localizedDescription)",
                        category: "CollectionWindows"
                    )
                }
            }
        }
    }
}
