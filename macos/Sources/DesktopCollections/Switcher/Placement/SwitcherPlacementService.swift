import AppKit
import CoreGraphics
import Foundation

struct SwitcherPlacementContext {
    var spacesAPI: HammerspoonSpaces
    var displays: [DisplayInfo]
    var desktopSpaceIDByDisplayID: [String: [Int: SpaceID]]
    var managedDisplayIDByDisplayID: [String: String]
    var monitorLabelForDisplayIndex: (Int) -> String
    var desktopLabelForNumber: (Int) -> String
    var resolveWindowSpaces: ((WindowID, Set<SpaceID>) -> FullscreenSpaceResolution)? = nil
    var observeManagedDisplays: (([ManagedDisplaySpaces]) -> Void)? = nil
}

final class SwitcherPlacementService {
    private struct WindowDiscovery {
        var ids: [WindowID]
        var isComplete: Bool
    }

    private struct SpaceDesktopMapping {
        var displayIndex: Int
        var displayID: String
        var desktopNumber: Int
    }

    private var statusCache: [String: SwitcherAppPlacementStatus] = [:]
    private var cacheGeneration = 0
    private var managedWindowIDsSnapshot: [WindowID]?
    private var managedSpaceIDsByWindowIDSnapshot: [WindowID: [SpaceID]] = [:]
    private var managedDisplayIdentifierBySpaceIDSnapshot: [SpaceID: String] = [:]
    private var managedWindowIDsByProcessIDSnapshot: [pid_t: [WindowID]]?
    private var allWindowIDsByProcessIDSnapshot: [pid_t: [WindowID]]?
    private var allWindowInfoWasComplete = true
    private var windowDiscoveryByProcessID: [pid_t: WindowDiscovery] = [:]
    private var knownWindowsByProcessID: [pid_t: SwitcherKnownWindows] = [:]

    func invalidateCache() {
        statusCache.removeAll()
        cacheGeneration += 1
        managedWindowIDsSnapshot = nil
        managedSpaceIDsByWindowIDSnapshot.removeAll()
        managedDisplayIdentifierBySpaceIDSnapshot.removeAll()
        managedWindowIDsByProcessIDSnapshot = nil
        allWindowIDsByProcessIDSnapshot = nil
        allWindowInfoWasComplete = true
        windowDiscoveryByProcessID.removeAll()
        knownWindowsByProcessID.removeAll()
    }

    func installKnownWindowsSnapshot(_ windowsByProcessID: [pid_t: SwitcherKnownWindows]) {
        statusCache.removeAll()
        cacheGeneration += 1
        managedWindowIDsSnapshot = nil
        managedSpaceIDsByWindowIDSnapshot.removeAll()
        managedDisplayIdentifierBySpaceIDSnapshot.removeAll()
        managedWindowIDsByProcessIDSnapshot = nil
        allWindowIDsByProcessIDSnapshot = nil
        allWindowInfoWasComplete = true
        windowDiscoveryByProcessID.removeAll()
        knownWindowsByProcessID = windowsByProcessID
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
                detail: "Desktop Collections could not map this collection to native Space IDs."
            )
            statusCache[cacheKey] = status
            return status
        }

        let spaceMap = buildSpaceDesktopMap(context: context)
        let knownWindows = knownWindows(for: application, context: context)
        let placements = knownWindows.ids.compactMap { windowID -> SwitcherWindowPlacementSummary? in
            guard let spaceIDSet = knownWindows.spaceIDsByWindowID[windowID],
                  !spaceIDSet.isEmpty else {
                return nil
            }

            let spaceIDs = Array(spaceIDSet).sorted()
            return SwitcherWindowPlacementSummary(
                windowID: windowID,
                spaceIDs: spaceIDs,
                expectedSpaceIDs: spaceIDs.filter { expectedSpaceIDs.contains($0) },
                suggestedTargetSpaceID: spaceIDSet.isDisjoint(with: expectedSpaceIDs) ?
                    targetSpaceID(
                        forWindowCurrentSpaceIDs: spaceIDs,
                        configuration: configuration,
                        context: context,
                        spaceMap: spaceMap
                    ) :
                    nil
            )
        }

        let formatter = SwitcherPlacementStatusFormatter { spaceID in
            self.spaceLocation(spaceID, context: context, spaceMap: spaceMap)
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

    func windowPresence(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration,
        context: SwitcherPlacementContext
    ) -> SwitcherCollectionWindowPresence {
        let expectedSpaceIDs = targetSpaceIDs(for: configuration, context: context)
        let knownWindows = knownWindows(for: application, context: context)
        let reportedWindowSpaceIDs = knownWindows.ids.map { windowID in
            knownWindows.spaceIDsByWindowID[windowID].map(Array.init)
        }
        let presence = SwitcherWindowPresenceResolver.presence(
            expectedSpaceIDs: expectedSpaceIDs,
            reportedWindowSpaceIDs: reportedWindowSpaceIDs
        )
        return presence == .absent && !knownWindows.isComplete ? .unknown : presence
    }

    func knownWindowSpaceIDs(
        for application: NSRunningApplication,
        context: SwitcherPlacementContext
    ) -> Set<SpaceID> {
        knownWindows(for: application, context: context).spaceIDs
    }

    func knownWindowIDs(
        for application: NSRunningApplication,
        context: SwitcherPlacementContext
    ) -> Set<WindowID> {
        knownWindows(for: application, context: context).ids
    }

    func knownWindows(
        for application: NSRunningApplication,
        context: SwitcherPlacementContext
    ) -> SwitcherKnownWindows {
        knownWindows(processID: application.processIdentifier, context: context)
    }

    func knownWindows(
        processID: pid_t,
        context: SwitcherPlacementContext
    ) -> SwitcherKnownWindows {
        if let cached = knownWindowsByProcessID[processID] {
            return cached
        }

        let discovery = windowDiscovery(processID: processID, context: context)
        let managedSpacesByWindowID = managedSpaceIDsByWindowIDSnapshot
        let built = SwitcherKnownWindowsBuilder.make(
            ids: Set(discovery.ids),
            spaceIDsForWindowID: { windowID in
                if let cachedSpaces = managedSpacesByWindowID[windowID], !cachedSpaces.isEmpty {
                    return cachedSpaces
                }
                return try context.spacesAPI.windowSpaces(windowID)
            },
            resolveWindowSpaces: context.resolveWindowSpaces
        )
        let knownWindows = SwitcherKnownWindows(
            ids: built.ids,
            spaceIDs: built.spaceIDs,
            spaceIDsByWindowID: built.spaceIDsByWindowID,
            rawSpaceIDsByWindowID: built.rawSpaceIDsByWindowID,
            fullscreenSpaceIDsByWindowID: built.fullscreenSpaceIDsByWindowID,
            isComplete: discovery.isComplete && built.isComplete
        )
        knownWindowsByProcessID[processID] = knownWindows
        return knownWindows
    }

    func knownWindowIDs(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration,
        context: SwitcherPlacementContext
    ) -> Set<WindowID> {
        let expectedSpaceIDs = targetSpaceIDs(for: configuration, context: context)
        guard !expectedSpaceIDs.isEmpty else {
            return []
        }

        return SwitcherFreshWindowInventory.windowIDs(
            in: knownWindows(for: application, context: context),
            intersecting: expectedSpaceIDs
        )
    }

    private func cacheKey(
        application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> String {
        SwitcherPlacementCacheKey.make(
            generation: cacheGeneration,
            configuration: configuration,
            processID: application.processIdentifier
        )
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

    private func buildSpaceDesktopMap(context: SwitcherPlacementContext) -> [SpaceID: SpaceDesktopMapping] {
        var map: [SpaceID: SpaceDesktopMapping] = [:]
        for (displayIndex, display) in context.displays.enumerated() {
            guard let desktopMap = context.desktopSpaceIDByDisplayID[display.id] else {
                continue
            }
            for (desktopNumber, spaceID) in desktopMap {
                map[spaceID] = SpaceDesktopMapping(
                    displayIndex: displayIndex,
                    displayID: display.id,
                    desktopNumber: desktopNumber
                )
            }
        }
        return map
    }

    private func targetSpaceID(
        forWindowCurrentSpaceIDs currentSpaceIDs: [SpaceID],
        configuration: DesktopConfiguration,
        context: SwitcherPlacementContext,
        spaceMap: [SpaceID: SpaceDesktopMapping]
    ) -> SpaceID? {
        for currentSpaceID in currentSpaceIDs {
            if let mapped = spaceMap[currentSpaceID],
               let desktopNumber = configuration.assignments[mapped.displayID],
               let targetSpaceID = context.desktopSpaceIDByDisplayID[mapped.displayID]?[desktopNumber] {
                return targetSpaceID
            }
            guard let managedDisplayIdentifier = managedDisplayIdentifier(for: currentSpaceID, context: context),
                  let displayID = context.managedDisplayIDByDisplayID.first(where: { $0.value == managedDisplayIdentifier })?.key,
                  let desktopNumber = configuration.assignments[displayID],
                  let targetSpaceID = context.desktopSpaceIDByDisplayID[displayID]?[desktopNumber] else {
                continue
            }
            return targetSpaceID
        }
        return nil
    }

    private func managedDisplayIdentifier(
        for spaceID: SpaceID,
        context: SwitcherPlacementContext
    ) -> String? {
        if let cached = managedDisplayIdentifierBySpaceIDSnapshot[spaceID] {
            return cached
        }
        guard let identifier = try? context.spacesAPI.spaceDisplay(spaceID) else {
            return nil
        }
        managedDisplayIdentifierBySpaceIDSnapshot[spaceID] = identifier
        return identifier
    }

    private func windowDiscovery(
        processID: pid_t,
        context: SwitcherPlacementContext
    ) -> WindowDiscovery {
        if let cached = windowDiscoveryByProcessID[processID] {
            return cached
        }

        let managedByPID = ensureManagedWindowIndex(context: context)
        let managedMatches = managedByPID[processID] ?? []

        let allByPID = ensureAllWindowIndex()
        guard allWindowInfoWasComplete else {
            let discovery = WindowDiscovery(ids: managedMatches, isComplete: false)
            windowDiscoveryByProcessID[processID] = discovery
            return discovery
        }

        let allMatches = allByPID[processID] ?? []
        let combined: [WindowID]
        if managedMatches.isEmpty {
            combined = allMatches
        } else if allMatches.isEmpty {
            combined = managedMatches
        } else {
            var seen = Set(managedMatches)
            var merged = managedMatches
            for windowID in allMatches where seen.insert(windowID).inserted {
                merged.append(windowID)
            }
            combined = merged
        }

        let discovery = WindowDiscovery(ids: combined, isComplete: true)
        windowDiscoveryByProcessID[processID] = discovery
        return discovery
    }

    private func ensureManagedWindowIndex(context: SwitcherPlacementContext) -> [pid_t: [WindowID]] {
        if let cached = managedWindowIDsByProcessIDSnapshot {
            return cached
        }
        let managedWindowIDs = managedSpaceWindowIDs(context: context)
        let descriptions = windowDescriptions(for: managedWindowIDs)
        let indexed = SwitcherWindowInfoIndex.windowIDsByProcessID(from: descriptions)
        managedWindowIDsByProcessIDSnapshot = indexed
        return indexed
    }

    private func ensureAllWindowIndex() -> [pid_t: [WindowID]] {
        if let cached = allWindowIDsByProcessIDSnapshot {
            return cached
        }
        guard let windowInfo = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            allWindowInfoWasComplete = false
            allWindowIDsByProcessIDSnapshot = [:]
            return [:]
        }
        allWindowInfoWasComplete = true
        let indexed = SwitcherWindowInfoIndex.windowIDsByProcessID(from: windowInfo)
        allWindowIDsByProcessIDSnapshot = indexed
        return indexed
    }

    private func managedSpaceWindowIDs(context: SwitcherPlacementContext) -> [WindowID] {
        if let managedWindowIDsSnapshot {
            return managedWindowIDsSnapshot
        }

        do {
            var seen = Set<WindowID>()
            var windowIDs: [WindowID] = []
            var spacesByWindow: [WindowID: [SpaceID]] = [:]
            var displayBySpace: [SpaceID: String] = [:]
            let managedDisplays = try context.spacesAPI.managedDisplaySpaces()
            context.observeManagedDisplays?(managedDisplays)
            for display in managedDisplays {
                for space in display.spaces where space.kind == .user || space.kind == .fullscreen {
                    displayBySpace[space.id] = display.displayIdentifier
                    do {
                        for windowID in try context.spacesAPI.windowsForKnownValidSpace(space.id) {
                            spacesByWindow[windowID, default: []].append(space.id)
                            if seen.insert(windowID).inserted {
                                windowIDs.append(windowID)
                            }
                        }
                    } catch {
                        PlacementDiagnostics.append(
                            "ENUM windows-for-space failed space=\(space.id) error=\(error.localizedDescription)"
                        )
                        NSLog(
                            "Desktop Collections could not read windows for space \(space.id): \(error.localizedDescription)"
                        )
                    }
                }
            }
            managedWindowIDsSnapshot = windowIDs
            managedSpaceIDsByWindowIDSnapshot = spacesByWindow
            managedDisplayIdentifierBySpaceIDSnapshot = displayBySpace
            return windowIDs
        } catch {
            PlacementDiagnostics.append("ENUM managed-space-windows failed error=\(error.localizedDescription)")
            NSLog("Desktop Collections could not enumerate managed space windows: \(error.localizedDescription)")
            managedWindowIDsSnapshot = []
            managedSpaceIDsByWindowIDSnapshot = [:]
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

    private func spaceLocation(
        _ spaceID: SpaceID,
        context: SwitcherPlacementContext,
        spaceMap: [SpaceID: SpaceDesktopMapping]
    ) -> SwitcherSpaceLocation? {
        if let mapped = spaceMap[spaceID] {
            return SwitcherSpaceLocation(
                displayIndex: mapped.displayIndex,
                desktopNumber: mapped.desktopNumber,
                spaceID: spaceID,
                label: WorkspaceNameFormatter.locationCode(
                    displayIndex: mapped.displayIndex,
                    desktopNumber: mapped.desktopNumber
                ),
                detailLabel: "\(context.monitorLabelForDisplayIndex(mapped.displayIndex)) \(context.desktopLabelForNumber(mapped.desktopNumber))"
            )
        }

        if let managedDisplayIdentifier = managedDisplayIdentifier(for: spaceID, context: context),
           let displayID = context.managedDisplayIDByDisplayID.first(where: { $0.value == managedDisplayIdentifier })?.key,
           let displayIndex = context.displays.firstIndex(where: { $0.id == displayID }) {
            return SwitcherSpaceLocation(
                displayIndex: displayIndex,
                desktopNumber: Int.max,
                spaceID: spaceID,
                label: "M\(displayIndex + 1) S\(spaceID)",
                detailLabel: "\(context.monitorLabelForDisplayIndex(displayIndex)) S\(spaceID)"
            )
        }

        return SwitcherSpaceLocation(
            displayIndex: Int.max,
            desktopNumber: Int.max,
            spaceID: spaceID,
            label: "S\(spaceID)"
        )
    }
}
