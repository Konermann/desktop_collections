import AppKit
import CoreGraphics
import Foundation

struct SwitcherPlacementContext {
    var spacesAPI: HammerspoonSpaces
    var displays: [DisplayInfo]
    var desktopSpaceIDByDisplayID: [String: [Int: SpaceID]]
    var managedDisplayIDByDisplayID: [String: String]
    var monitorLabelForDisplayIndex: (Int) -> String
}

final class SwitcherPlacementService {
    private struct WindowDiscovery {
        var ids: [WindowID]
        var isComplete: Bool
    }

    private var statusCache: [String: SwitcherAppPlacementStatus] = [:]
    private var cacheGeneration = 0
    private var managedWindowIDsSnapshot: [WindowID]?

    func invalidateCache() {
        statusCache.removeAll()
        cacheGeneration += 1
        managedWindowIDsSnapshot = nil
    }

    func cachedStatus(
        for application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus? {
        statusCache[cacheKey(application: application, configuration: configuration)]
    }

    func status(
        for application: NSRunningApplication,
        appName: String,
        configuration: DesktopConfiguration,
        context: SwitcherPlacementContext
    ) -> SwitcherAppPlacementStatus {
        let cacheKey = cacheKey(application: application, configuration: configuration)
        if let cachedStatus = statusCache[cacheKey] {
            return cachedStatus
        }

        let expectedSpaceIDs = targetSpaceIDs(for: configuration, context: context)
        guard !expectedSpaceIDs.isEmpty else {
            let status = SwitcherAppPlacementStatus(
                isMisplaced: false,
                note: "No desktop map",
                detail: "SpaceSets could not map this collection to native Space IDs."
            )
            statusCache[cacheKey] = status
            return status
        }

        let placements = windowIDs(for: application, context: context).compactMap { windowID -> SwitcherWindowPlacementSummary? in
            guard let spaceIDs = try? context.spacesAPI.windowSpaces(windowID),
                  !spaceIDs.isEmpty else {
                return nil
            }

            let windowSpaceSet = Set(spaceIDs)
            return SwitcherWindowPlacementSummary(
                windowID: windowID,
                spaceIDs: spaceIDs,
                expectedSpaceIDs: spaceIDs.filter { expectedSpaceIDs.contains($0) },
                suggestedTargetSpaceID: windowSpaceSet.isDisjoint(with: expectedSpaceIDs) ?
                    targetSpaceID(forWindowCurrentSpaceIDs: spaceIDs, configuration: configuration, context: context) :
                    nil
            )
        }

        let formatter = SwitcherPlacementStatusFormatter { spaceID in
            self.spaceLocation(spaceID, context: context)
        }
        let status = formatter.status(
            appName: appName,
            placements: placements,
            expectedSpaceIDs: expectedSpaceIDs
        )
        statusCache[cacheKey] = status
        return status
    }

    func waitForWindow(
        _ windowID: WindowID,
        toReach targetSpaceID: SpaceID,
        spacesAPI: HammerspoonSpaces,
        timeout: TimeInterval = 0.55
    ) -> [SpaceID]? {
        let deadline = Date().addingTimeInterval(timeout)
        var latestSpaceIDs: [SpaceID]?

        repeat {
            latestSpaceIDs = try? spacesAPI.windowSpaces(windowID)
            if latestSpaceIDs?.contains(targetSpaceID) == true {
                return latestSpaceIDs
            }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.03))
        } while Date() < deadline

        return latestSpaceIDs
    }

    func formatSpaceIDs(_ spaceIDs: [SpaceID]?) -> String {
        guard let spaceIDs else {
            return "unknown"
        }
        return "[\(spaceIDs.map(String.init).joined(separator: ", "))]"
    }

    func displayIDsContainingWindows(
        for application: NSRunningApplication,
        context: SwitcherPlacementContext
    ) -> Set<String> {
        windowIDs(for: application, context: context).reduce(into: Set<String>()) { result, windowID in
            if let displayID = displayID(forWindowID: windowID, context: context) {
                result.insert(displayID)
            }
        }
    }

    func preferredDisplayIDForActivatedWindow(
        for application: NSRunningApplication,
        context: SwitcherPlacementContext
    ) -> String? {
        if let displayID = frontmostDisplayID(for: application, context: context) {
            return displayID
        }

        let displayIDs = displayIDsContainingWindows(for: application, context: context)
        if let focusedDisplayID = focusedDisplayID(context: context),
           displayIDs.contains(focusedDisplayID) {
            return focusedDisplayID
        }

        guard displayIDs.count == 1 else {
            return nil
        }
        return displayIDs.first
    }

    func windowPresence(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration,
        context: SwitcherPlacementContext
    ) -> SwitcherCollectionWindowPresence {
        let expectedSpaceIDs = targetSpaceIDs(for: configuration, context: context)
        let discovery = windowDiscovery(for: application, context: context)
        let reportedWindowSpaceIDs = discovery.ids.map { windowID in
            try? context.spacesAPI.windowSpaces(windowID)
        }
        let presence = SwitcherWindowPresenceResolver.presence(
            expectedSpaceIDs: expectedSpaceIDs,
            reportedWindowSpaceIDs: reportedWindowSpaceIDs
        )
        return presence == .absent && !discovery.isComplete ? .unknown : presence
    }

    func knownWindowSpaceIDs(
        for application: NSRunningApplication,
        context: SwitcherPlacementContext
    ) -> Set<SpaceID> {
        Set(windowIDs(for: application, context: context).flatMap { windowID in
            (try? context.spacesAPI.windowSpaces(windowID)) ?? []
        })
    }

    private func cacheKey(
        application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> String {
        "\(cacheGeneration):\(configuration.id.uuidString):\(application.processIdentifier)"
    }

    func targetSpaceIDs(
        for configuration: DesktopConfiguration,
        context: SwitcherPlacementContext
    ) -> Set<SpaceID> {
        Set(context.displays.compactMap { display in
            guard let desktopNumber = configuration.assignments[display.id] else {
                return nil
            }
            return context.desktopSpaceIDByDisplayID[display.id]?[desktopNumber]
        })
    }

    private func targetSpaceID(
        forWindowCurrentSpaceIDs currentSpaceIDs: [SpaceID],
        configuration: DesktopConfiguration,
        context: SwitcherPlacementContext
    ) -> SpaceID? {
        for currentSpaceID in currentSpaceIDs {
            guard let managedDisplayIdentifier = try? context.spacesAPI.spaceDisplay(currentSpaceID),
                  let displayID = context.managedDisplayIDByDisplayID.first(where: { $0.value == managedDisplayIdentifier })?.key,
                  let desktopNumber = configuration.assignments[displayID],
                  let targetSpaceID = context.desktopSpaceIDByDisplayID[displayID]?[desktopNumber] else {
                continue
            }
            return targetSpaceID
        }
        return nil
    }

    private func displayID(forSpaceID spaceID: SpaceID, context: SwitcherPlacementContext) -> String? {
        for (displayID, desktopMap) in context.desktopSpaceIDByDisplayID {
            if desktopMap.contains(where: { $0.value == spaceID }) {
                return displayID
            }
        }

        guard let managedDisplayIdentifier = try? context.spacesAPI.spaceDisplay(spaceID) else {
            return nil
        }
        return context.managedDisplayIDByDisplayID.first { $0.value == managedDisplayIdentifier }?.key
    }

    private func displayID(forWindowID windowID: WindowID, context: SwitcherPlacementContext) -> String? {
        guard let spaceIDs = try? context.spacesAPI.windowSpaces(windowID) else {
            return nil
        }

        for spaceID in spaceIDs {
            if let displayID = displayID(forSpaceID: spaceID, context: context) {
                return displayID
            }
        }
        return nil
    }

    private func frontmostDisplayID(
        for application: NSRunningApplication,
        context: SwitcherPlacementContext
    ) -> String? {
        guard let windowInfo = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        for window in windowInfo {
            guard isSwitcherWindow(window, ownedBy: application),
                  let displayID = displayID(forWindowInfo: window, context: context) else {
                continue
            }
            return displayID
        }

        return nil
    }

    private func displayID(
        forWindowInfo window: [String: Any],
        context: SwitcherPlacementContext
    ) -> String? {
        if let windowID = uint32Value(window[kCGWindowNumber as String]),
           let displayID = displayID(forWindowID: windowID, context: context) {
            return displayID
        }

        guard let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let x = SwitcherActivationService.cgFloatValue(bounds["X"]),
              let y = SwitcherActivationService.cgFloatValue(bounds["Y"]),
              let width = SwitcherActivationService.cgFloatValue(bounds["Width"]),
              let height = SwitcherActivationService.cgFloatValue(bounds["Height"]) else {
            return nil
        }

        let windowRect = CGRect(x: x, y: y, width: width, height: height)
        return context.displays
            .compactMap { display -> (id: String, area: CGFloat)? in
                guard let displayNumber = UInt32(display.id) else {
                    return nil
                }
                let displayBounds = CGDisplayBounds(CGDirectDisplayID(displayNumber))
                let area = windowRect.intersection(displayBounds).area
                return area > 0 ? (display.id, area) : nil
            }
            .max { $0.area < $1.area }?
            .id
    }

    private func focusedDisplayID(context: SwitcherPlacementContext) -> String? {
        guard let focusedSpaceID = try? context.spacesAPI.focusedSpace() else {
            return nil
        }
        return displayID(forSpaceID: focusedSpaceID, context: context)
    }

    private func windowIDs(
        for application: NSRunningApplication,
        context: SwitcherPlacementContext
    ) -> [WindowID] {
        windowDiscovery(for: application, context: context).ids
    }

    private func windowDiscovery(
        for application: NSRunningApplication,
        context: SwitcherPlacementContext
    ) -> WindowDiscovery {
        let managedWindowIDs = managedSpaceWindowIDs(context: context)
        let managedWindowDescriptions = windowDescriptions(for: managedWindowIDs)
        let managedMatches = matchingWindowIDs(in: managedWindowDescriptions, for: application)

        guard let windowInfo = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return WindowDiscovery(ids: managedMatches, isComplete: false)
        }

        return WindowDiscovery(
            ids: uniqueWindowIDs(
                managedMatches + matchingWindowIDs(in: windowInfo, for: application)
            ),
            isComplete: true
        )
    }

    private func managedSpaceWindowIDs(context: SwitcherPlacementContext) -> [WindowID] {
        if let managedWindowIDsSnapshot {
            return managedWindowIDsSnapshot
        }

        do {
            var seen = Set<WindowID>()
            var windowIDs: [WindowID] = []
            for display in try context.spacesAPI.managedDisplaySpaces() {
                for space in display.spaces where space.kind == .user || space.kind == .fullscreen {
                    do {
                        for windowID in try context.spacesAPI.windowsForSpace(space.id) where seen.insert(windowID).inserted {
                            windowIDs.append(windowID)
                        }
                    } catch {
                        PlacementDiagnostics.append(
                            "ENUM windows-for-space failed space=\(space.id) error=\(error.localizedDescription)"
                        )
                        NSLog(
                            "SpaceSets could not read windows for space \(space.id): \(error.localizedDescription)"
                        )
                    }
                }
            }
            managedWindowIDsSnapshot = windowIDs
            return windowIDs
        } catch {
            PlacementDiagnostics.append("ENUM managed-space-windows failed error=\(error.localizedDescription)")
            NSLog("SpaceSets could not enumerate managed space windows: \(error.localizedDescription)")
            managedWindowIDsSnapshot = []
            return []
        }
    }

    private func windowDescriptions(for windowIDs: [WindowID]) -> [[String: Any]] {
        guard !windowIDs.isEmpty else {
            return []
        }

        let numbers = windowIDs.map { NSNumber(value: $0) } as CFArray
        return CGWindowListCreateDescriptionFromArray(numbers) as? [[String: Any]] ?? []
    }

    private func matchingWindowIDs(
        in windowInfo: [[String: Any]],
        for application: NSRunningApplication
    ) -> [WindowID] {
        var seen = Set<WindowID>()
        return windowInfo.compactMap { window in
            guard isSwitcherWindow(window, ownedBy: application),
                  let windowNumber = uint32Value(window[kCGWindowNumber as String]),
                  seen.insert(windowNumber).inserted else {
                return nil
            }

            return windowNumber
        }
    }

    private func uniqueWindowIDs(_ windowIDs: [WindowID]) -> [WindowID] {
        var seen = Set<WindowID>()
        return windowIDs.filter { seen.insert($0).inserted }
    }

    private func isSwitcherWindow(
        _ window: [String: Any],
        ownedBy application: NSRunningApplication
    ) -> Bool {
        guard let layer = SwitcherActivationService.intValue(window[kCGWindowLayer as String]),
              layer == 0,
              let ownerPID = SwitcherActivationService.processIDValue(window[kCGWindowOwnerPID as String]),
              ownerPID == application.processIdentifier else {
            return false
        }

        if let alpha = SwitcherActivationService.cgFloatValue(window[kCGWindowAlpha as String]),
           alpha <= 0.05 {
            return false
        }

        guard let bounds = window[kCGWindowBounds as String] as? [String: Any] else {
            return false
        }
        guard let width = SwitcherActivationService.cgFloatValue(bounds["Width"]),
              let height = SwitcherActivationService.cgFloatValue(bounds["Height"]) else {
            return false
        }

        return width > 32 && height > 32
    }

    private func spaceLocation(
        _ spaceID: SpaceID,
        context: SwitcherPlacementContext
    ) -> SwitcherSpaceLocation? {
        for (displayIndex, display) in context.displays.enumerated() {
            guard let desktopMap = context.desktopSpaceIDByDisplayID[display.id] else {
                continue
            }

            if let desktopNumber = desktopMap.first(where: { $0.value == spaceID })?.key {
                return SwitcherSpaceLocation(
                    displayIndex: displayIndex,
                    desktopNumber: desktopNumber,
                    spaceID: spaceID,
                    label: "\(context.monitorLabelForDisplayIndex(displayIndex)) D\(desktopNumber)"
                )
            }
        }

        if let managedDisplayIdentifier = try? context.spacesAPI.spaceDisplay(spaceID),
           let displayID = context.managedDisplayIDByDisplayID.first(where: { $0.value == managedDisplayIdentifier })?.key,
           let displayIndex = context.displays.firstIndex(where: { $0.id == displayID }) {
            return SwitcherSpaceLocation(
                displayIndex: displayIndex,
                desktopNumber: Int.max,
                spaceID: spaceID,
                label: "\(context.monitorLabelForDisplayIndex(displayIndex)) S\(spaceID)"
            )
        }

        return SwitcherSpaceLocation(
            displayIndex: Int.max,
            desktopNumber: Int.max,
            spaceID: spaceID,
            label: "S\(spaceID)"
        )
    }

    private func uint32Value(_ value: Any?) -> UInt32? {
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

private extension CGRect {
    var area: CGFloat {
        guard !isNull, !isEmpty else {
            return 0
        }
        return width * height
    }
}
