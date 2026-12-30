import AppKit
import CoreGraphics
import Foundation

struct SwitcherPlacementContext {
    var spacesAPI: HammerspoonSpaces
    var displays: [DisplayInfo]
    var desktopSpaceIDByDisplayID: [String: [Int: SpaceID]]
    var resolveWindowSpaces: ((WindowID, Set<SpaceID>) -> FullscreenSpaceResolution)? = nil
    var observeManagedDisplays: (([ManagedDisplaySpaces]) -> Void)? = nil
}

final class SwitcherPlacementService {
    private struct StatusKey: Hashable {
        var collectionID: UUID
        var processID: pid_t
    }

    /// Knows the names of all desktops and collections, which are part of the statuses.
    var formatter = SwitcherPlacementStatusFormatter() {
        didSet {
            if formatter != oldValue {
                statusCache.removeAll()
            }
        }
    }

    private var statusCache: [StatusKey: SwitcherAppPlacementStatus] = [:]
    private var managedWindowIDsSnapshot: [WindowID]?
    private var managedSpaceIDsByWindowIDSnapshot: [WindowID: [SpaceID]] = [:]
    private var windowIDsByProcessIDSnapshot: [pid_t: [WindowID]]?
    private var windowInfoWasComplete = true
    private var couldReadEverySpace = true
    private var knownWindowsByProcessID: [pid_t: SwitcherKnownWindows] = [:]

    func invalidateCache() {
        statusCache.removeAll()
        managedWindowIDsSnapshot = nil
        managedSpaceIDsByWindowIDSnapshot.removeAll()
        windowIDsByProcessIDSnapshot = nil
        windowInfoWasComplete = true
        couldReadEverySpace = true
        knownWindowsByProcessID.removeAll()
    }

    /// Keeps the finished statuses when no window has moved, so that nothing has to be drawn again.
    /// - Returns: Whether something is different now.
    @discardableResult
    func installKnownWindowsSnapshot(_ windowsByProcessID: [pid_t: SwitcherKnownWindows]) -> Bool {
        guard knownWindowsByProcessID != windowsByProcessID else {
            return false
        }
        invalidateCache()
        knownWindowsByProcessID = windowsByProcessID
        return true
    }

    /// Only a finished status, without asking macOS.
    func cachedStatus(for application: NSRunningApplication, in collectionID: UUID) -> SwitcherAppPlacementStatus? {
        statusCache[StatusKey(collectionID: collectionID, processID: application.facts.processID)]
    }

    func status(
        for application: NSRunningApplication,
        in collectionID: UUID,
        context: @autoclosure () -> SwitcherPlacementContext
    ) -> SwitcherAppPlacementStatus {
        if let status = cachedStatus(for: application, in: collectionID) {
            return status
        }
        let knownWindows = knownWindows(for: application, context: context())
        let status = formatter.status(
            windows: knownWindows.spaceIDsByWindowID.values.filter { !$0.isEmpty },
            isComplete: knownWindows.isComplete,
            in: collectionID
        )
        statusCache[StatusKey(collectionID: collectionID, processID: application.facts.processID)] = status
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
        knownWindows(processID: application.facts.processID, context: context)
    }

    func knownWindows(
        processID: pid_t,
        context: SwitcherPlacementContext
    ) -> SwitcherKnownWindows {
        if let cached = knownWindowsByProcessID[processID] {
            return cached
        }

        let windowIDs = windowIDsByProcessID(context: context)[processID] ?? []
        let managedSpacesByWindowID = managedSpaceIDsByWindowIDSnapshot
        let built = SwitcherKnownWindowsBuilder.make(
            ids: Set(windowIDs),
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
            isComplete: windowInfoWasComplete && built.isComplete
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

    private func windowIDsByProcessID(context: SwitcherPlacementContext) -> [pid_t: [WindowID]] {
        if let windowIDsByProcessIDSnapshot {
            return windowIDsByProcessIDSnapshot
        }
        let windowInfo = windowInfo(for: managedSpaceWindowIDs(context: context))
        windowInfoWasComplete = windowInfo != nil && couldReadEverySpace
        let indexed = SwitcherWindowInfoIndex.windowIDsByProcessID(from: windowInfo ?? [])
        windowIDsByProcessIDSnapshot = indexed
        return indexed
    }

    /// Asks only for windows on a Space. The complete list is much longer, because apps keep many hidden helper
    /// windows, and takes three times as long. It is used when the Spaces could not be read.
    private func windowInfo(for windowIDs: [WindowID]) -> [[String: Any]]? {
        guard !windowIDs.isEmpty else {
            return CGWindowListCopyWindowInfo(
                [.optionAll, .excludeDesktopElements],
                kCGNullWindowID
            ) as? [[String: Any]]
        }
        // The array holds the plain numbers, not objects.
        var values = windowIDs.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        return CFArrayCreate(nil, &values, values.count, nil).flatMap(CGWindowListCreateDescriptionFromArray)
            as? [[String: Any]]
    }

    private func managedSpaceWindowIDs(context: SwitcherPlacementContext) -> [WindowID] {
        if let managedWindowIDsSnapshot {
            return managedWindowIDsSnapshot
        }

        do {
            var seen = Set<WindowID>()
            var windowIDs: [WindowID] = []
            var spacesByWindow: [WindowID: [SpaceID]] = [:]
            let managedDisplays = try context.spacesAPI.managedDisplaySpaces()
            context.observeManagedDisplays?(managedDisplays)
            for display in managedDisplays {
                for space in display.spaces where space.kind == .user || space.kind == .fullscreen {
                    do {
                        for windowID in try context.spacesAPI.windowsForKnownValidSpace(space.id) {
                            spacesByWindow[windowID, default: []].append(space.id)
                            if seen.insert(windowID).inserted {
                                windowIDs.append(windowID)
                            }
                        }
                    } catch {
                        couldReadEverySpace = false
                        desktopCollectionsDebugLog(
                            "could not read windows for space=\(space.id) error=\(error.localizedDescription)",
                            category: "Placement"
                        )
                    }
                }
            }
            managedWindowIDsSnapshot = windowIDs
            managedSpaceIDsByWindowIDSnapshot = spacesByWindow
            return windowIDs
        } catch {
            desktopCollectionsDebugLog(
                "could not read managed spaces error=\(error.localizedDescription)",
                category: "Placement"
            )
            managedWindowIDsSnapshot = []
            managedSpaceIDsByWindowIDSnapshot = [:]
            return []
        }
    }
}
