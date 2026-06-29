import AppKit
import CoreGraphics
import Foundation

extension AppDelegate {
    func prepareApplicationForSwitcherPreview(_ application: NSRunningApplication) {
        guard let configuration = selectedSwitcherConfiguration else {
            return
        }

        if desktopSpaceIDByDisplayID.isEmpty || managedDisplayIDByDisplayID.isEmpty {
            refreshDesktopSpaceCache()
        }

        let targetSpaces = selectedCollectionTargetSpaceIDs()
        guard !targetSpaces.isEmpty else {
            return
        }

        for windowID in windowIDs(for: application) {
            moveWindowToSelectedCollectionSpaceIfNeeded(
                windowID: windowID,
                configuration: configuration,
                targetSpaces: targetSpaces
            )
        }
    }

    func moveWindowToSelectedCollectionSpaceIfNeeded(
        windowID: WindowID,
        configuration: DesktopConfiguration,
        targetSpaces: Set<SpaceID>
    ) {
        do {
            let currentSpaceIDs = try spacesAPI.windowSpaces(windowID)
            let currentSpaceIDSet = Set(currentSpaceIDs)
            guard !currentSpaceIDs.isEmpty,
                  currentSpaceIDSet.isDisjoint(with: targetSpaces),
                  let targetSpaceID = targetSpaceID(
                    forWindowCurrentSpaceIDs: currentSpaceIDs,
                    configuration: configuration
                  ) else {
                return
            }

            try spacesAPI.moveWindowToSpace(windowID: windowID, spaceID: targetSpaceID)
        } catch {
            NSLog("SpaceSets could not move window \(windowID) before preview: \(error.localizedDescription)")
        }
    }

    func windowIDs(for application: NSRunningApplication) -> [WindowID] {
        guard let windowInfo = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var seen = Set<WindowID>()
        return windowInfo.compactMap { window in
            guard let layer = intValue(window[kCGWindowLayer as String]),
                  layer == 0,
                  let ownerPID = processIDValue(window[kCGWindowOwnerPID as String]),
                  ownerPID == application.processIdentifier,
                  let windowNumber = uint32Value(window[kCGWindowNumber as String]),
                  seen.insert(windowNumber).inserted,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let width = cgFloatValue(bounds["Width"]),
                  let height = cgFloatValue(bounds["Height"]),
                  width > 32,
                  height > 32 else {
                return nil
            }

            return windowNumber
        }
    }

    func uint32Value(_ value: Any?) -> UInt32? {
        if let number = value as? NSNumber {
            return number.uint32Value
        }
        if let int = value as? Int {
            return UInt32(int)
        }
        if let uint32 = value as? UInt32 {
            return uint32
        }
        return nil
    }
}
