import AppKit
import CoreGraphics
import Foundation

enum SwitcherFreshWindowInventory {
    static func capture(
        processID: pid_t,
        context: SwitcherPlacementContext
    ) -> SwitcherKnownWindows {
        guard let windowInfo = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return SwitcherKnownWindows(
                ids: [],
                spaceIDs: [],
                spaceIDsByWindowID: [:],
                isComplete: false
            )
        }

        if let managedDisplays = try? context.spacesAPI.managedDisplaySpaces() {
            context.observeManagedDisplays?(managedDisplays)
        }
        let ids = matchingWindowIDs(in: windowInfo, ownerProcessID: processID)
        return SwitcherKnownWindowsBuilder.make(
            ids: ids,
            spaceIDsForWindowID: context.spacesAPI.windowSpaces,
            resolveWindowSpaces: context.resolveWindowSpaces
        )
    }

    static func windowIDs(
        in knownWindows: SwitcherKnownWindows,
        intersecting expectedSpaceIDs: Set<SpaceID>
    ) -> Set<WindowID> {
        Set(knownWindows.ids.filter { windowID in
            guard let spaceIDs = knownWindows.spaceIDsByWindowID[windowID] else {
                return false
            }
            return !spaceIDs.isDisjoint(with: expectedSpaceIDs)
        })
    }

    private static func matchingWindowIDs(
        in windowInfo: [[String: Any]],
        ownerProcessID: pid_t
    ) -> Set<WindowID> {
        Set(windowInfo.compactMap { window in
            guard let layer = SwitcherActivationService.intValue(
                window[kCGWindowLayer as String]
            ), layer == 0,
            SwitcherActivationService.processIDValue(
                window[kCGWindowOwnerPID as String]
            ) == ownerProcessID,
            (SwitcherActivationService.cgFloatValue(
                window[kCGWindowAlpha as String]
            ) ?? 1) > 0.05,
            let bounds = window[kCGWindowBounds as String] as? [String: Any],
            let width = SwitcherActivationService.cgFloatValue(bounds["Width"]),
            let height = SwitcherActivationService.cgFloatValue(bounds["Height"]),
            width > 32, height > 32,
            let windowID = SwitcherActivationService.windowIDValue(
                window[kCGWindowNumber as String]
            ) else {
                return nil
            }
            return windowID
        })
    }
}

extension SwitcherPlacementService {
    func refreshedKnownWindows(
        for application: NSRunningApplication,
        context: SwitcherPlacementContext
    ) -> SwitcherKnownWindows {
        SwitcherFreshWindowInventory.capture(
            processID: application.processIdentifier,
            context: context
        )
    }

    func refreshedKnownWindowIDs(
        for application: NSRunningApplication,
        context: SwitcherPlacementContext
    ) -> Set<WindowID> {
        refreshedKnownWindows(for: application, context: context).ids
    }

    func refreshedKnownWindowIDs(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration,
        context: SwitcherPlacementContext
    ) -> Set<WindowID> {
        let expectedSpaceIDs = targetSpaceIDs(for: configuration, context: context)
        guard !expectedSpaceIDs.isEmpty else {
            return []
        }
        return SwitcherFreshWindowInventory.windowIDs(
            in: refreshedKnownWindows(for: application, context: context),
            intersecting: expectedSpaceIDs
        )
    }
}
