import AppKit
import CoreGraphics
import Foundation

struct SwitcherAppPlacementStatus {
    var isMisplaced: Bool
    var note: String
    var detail: String
}

private struct SwitcherWindowSpacePlacement {
    var windowID: WindowID
    var spaceIDs: [SpaceID]
    var expectedSpaceIDs: [SpaceID]
    var suggestedTargetSpaceID: SpaceID?

    var isInExpectedCollection: Bool {
        !expectedSpaceIDs.isEmpty
    }
}

extension AppDelegate {
    func switcherPlacementStatus(
        for application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus {
        return SpaceSetsProfiler.measure(
            "Switcher.placementStatus",
            thresholdMs: 4,
            metadata: "pid=\(application.processIdentifier) app=\"\(switcherAppName(for: application))\" collection=\"\(configuration.name)\""
        ) {
        if desktopSpaceIDByDisplayID.isEmpty || managedDisplayIDByDisplayID.isEmpty {
            refreshDesktopSpaceCache()
        }

        let cacheKey = switcherPlacementStatusCacheKey(
            application: application,
            configuration: configuration
        )
        if let cachedStatus = switcherPlacementStatusCache[cacheKey] {
            return cachedStatus
        }

        let expectedSpaceIDs = targetSpaceIDs(for: configuration)
        guard !expectedSpaceIDs.isEmpty else {
            let status = SwitcherAppPlacementStatus(
                isMisplaced: false,
                note: "No desktop map",
                detail: "SpaceSets could not map this collection to native Space IDs."
            )
            switcherPlacementStatusCache[cacheKey] = status
            return status
        }

        let placements = windowIDs(for: application).compactMap { windowID -> SwitcherWindowSpacePlacement? in
            guard let spaceIDs = try? spacesAPI.windowSpaces(windowID),
                  !spaceIDs.isEmpty else {
                return nil
            }

            let windowSpaceSet = Set(spaceIDs)
            return SwitcherWindowSpacePlacement(
                windowID: windowID,
                spaceIDs: spaceIDs,
                expectedSpaceIDs: spaceIDs.filter { expectedSpaceIDs.contains($0) },
                suggestedTargetSpaceID: windowSpaceSet.isDisjoint(with: expectedSpaceIDs) ?
                    targetSpaceID(forWindowCurrentSpaceIDs: spaceIDs, configuration: configuration) :
                    nil
            )
        }

        let managedWindowCount = placements.count
        let correctPlacements = placements.filter(\.isInExpectedCollection)
        let knownSpaceIDs = Set(placements.flatMap(\.spaceIDs))
        let correctSpaceIDs = Set(correctPlacements.flatMap(\.expectedSpaceIDs))
        let displayedSpaceIDs = correctSpaceIDs.isEmpty ? knownSpaceIDs : correctSpaceIDs
        let locations = formattedSpaceLocations(Array(knownSpaceIDs))
        let displayedLocations = formattedSpaceLocations(Array(displayedSpaceIDs))
        let expectedLocations = formattedSpaceLocations(Array(expectedSpaceIDs))
        let suggestedTargetSpaceID = placements
            .filter { !$0.isInExpectedCollection }
            .compactMap(\.suggestedTargetSpaceID)
            .first
        let suggestedTargetLocation = suggestedTargetSpaceID
            .flatMap { formattedSpaceLocations([$0]).first }
        let note: String
        if displayedLocations.isEmpty {
            note = "Desktop unknown"
        } else if managedWindowCount > 0 && correctPlacements.isEmpty {
            let currentNote = summarizedSpaceLocations(displayedLocations)
            if let suggestedTargetLocation {
                note = "\(currentNote)\n→ \(suggestedTargetLocation)"
            } else {
                note = currentNote
            }
        } else {
            note = summarizedSpaceLocations(displayedLocations)
        }

        let isMisplaced = managedWindowCount > 0 && correctPlacements.isEmpty
        let detail: String
        if locations.isEmpty {
            detail = "\(switcherAppName(for: application)): no Space-managed windows reported. Expected \(expectedLocations.joined(separator: ", "))."
        } else if isMisplaced {
            let suggestion = suggestedTargetLocation.map { " Move a window to \($0) on the same monitor for this collection." } ?? ""
            detail = "\(switcherAppName(for: application)) is on \(locations.joined(separator: ", ")); expected \(expectedLocations.joined(separator: ", ")).\(suggestion)"
        } else if !correctSpaceIDs.isEmpty && correctSpaceIDs != knownSpaceIDs {
            let correctLocations = formattedSpaceLocations(Array(correctSpaceIDs))
            let otherLocations = formattedSpaceLocations(Array(knownSpaceIDs.subtracting(correctSpaceIDs)))
            detail = "\(switcherAppName(for: application)) has a window in the selected collection on \(correctLocations.joined(separator: ", ")). Other windows are on \(otherLocations.joined(separator: ", ")). Expected \(expectedLocations.joined(separator: ", "))."
        } else {
            detail = "\(switcherAppName(for: application)) is on \(locations.joined(separator: ", ")). Expected \(expectedLocations.joined(separator: ", "))."
        }

        let status = SwitcherAppPlacementStatus(
            isMisplaced: isMisplaced,
            note: note,
            detail: detail
        )
        switcherPlacementStatusCache[cacheKey] = status
        return status
        }
    }

    func switcherPlacementStatusForRendering(
        item: SwitcherItem,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus {
        guard let application = item.application else {
            let detail: String
            if let launchURL = item.launchURL {
                detail = "\(item.name) is not running. Activate it to launch \(launchURL.path)."
            } else {
                detail = "\(item.name) is not running and SpaceSets could not resolve a launch target."
            }
            return SwitcherAppPlacementStatus(
                isMisplaced: false,
                note: "Not running",
                detail: detail
            )
        }

        return switcherPlacementStatusForRendering(
            application: application,
            configuration: configuration
        )
    }

    func switcherPlacementStatusForRendering(
        application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus {
        if shouldDeferMissingSwitcherPlacementStatus {
            return cachedSwitcherPlacementStatus(for: application, configuration: configuration) ??
                pendingSwitcherPlacementStatus(for: application, configuration: configuration)
        }

        return switcherPlacementStatus(for: application, configuration: configuration)
    }

    func cachedSwitcherPlacementStatus(
        for application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus? {
        switcherPlacementStatusCache[switcherPlacementStatusCacheKey(
            application: application,
            configuration: configuration
        )]
    }

    func pendingSwitcherPlacementStatus(
        for application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus {
        SwitcherAppPlacementStatus(
            isMisplaced: false,
            note: "",
            detail: "\(switcherAppName(for: application)): desktop placement is still being checked."
        )
    }

    func scheduleSwitcherPlacementStatusRefresh() {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.switcherPanel?.isVisible == true else {
                return
            }

            let profiler = SpaceSetsProfiler(
                "Switcher.refreshPlacementAfterShow",
                metadata: "displayedRows=\(self.displayedSwitcherRows().count)"
            )
            let displayedRows = self.displayedSwitcherRows()
            let appCount = displayedRows.reduce(0) { $0 + $1.row.items.count }
            self.invalidateSwitcherPlacementStatusCache()
            for displayedRow in displayedRows {
                guard !displayedRow.row.isEverywhereRow else {
                    continue
                }
                for item in displayedRow.row.items {
                    guard let application = item.application else {
                        continue
                    }
                    _ = self.switcherPlacementStatus(
                        for: application,
                        configuration: displayedRow.row.configuration
                    )
                }
            }
            self.renderSwitcherItems()
            self.showSwitcherPanel()
            profiler.end("result=ok apps=\(appCount)")
        }
    }

    func switcherPlacementStatusCacheKey(
        application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> String {
        "\(switcherPlacementStatusCacheGeneration):\(configuration.id.uuidString):\(application.processIdentifier)"
    }

    @discardableResult
    func activateApplicationForSwitcher(
        _ application: NSRunningApplication,
        updateStatusOnFailure: Bool = false
    ) -> Bool {
        let activated = application.activate(options: [.activateAllWindows])
        if !activated && updateStatusOnFailure {
            setStatus("Could not activate \(switcherAppName(for: application)).", isError: true)
        }
        return activated
    }

    func waitForWindow(
        _ windowID: WindowID,
        toReach targetSpaceID: SpaceID,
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

    fileprivate func windowIDs(for application: NSRunningApplication) -> [WindowID] {
        let managedWindowIDs = managedSpaceWindowIDs()
        let managedWindowDescriptions = windowDescriptions(for: managedWindowIDs)
        let managedMatches = matchingWindowIDs(in: managedWindowDescriptions, for: application)

        guard let windowInfo = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return managedMatches
        }

        return uniqueWindowIDs(
            managedMatches + matchingWindowIDs(in: windowInfo, for: application)
        )
    }

    fileprivate func managedSpaceWindowIDs() -> [WindowID] {
        do {
            var seen = Set<WindowID>()
            var windowIDs: [WindowID] = []
            for display in try spacesAPI.managedDisplaySpaces() {
                for space in display.spaces where space.kind == .user || space.kind == .fullscreen {
                    do {
                        for windowID in try spacesAPI.windowsForSpace(space.id) where seen.insert(windowID).inserted {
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
            return windowIDs
        } catch {
            PlacementDiagnostics.append("ENUM managed-space-windows failed error=\(error.localizedDescription)")
            NSLog("SpaceSets could not enumerate managed space windows: \(error.localizedDescription)")
            return []
        }
    }

    fileprivate func windowDescriptions(for windowIDs: [WindowID]) -> [[String: Any]] {
        guard !windowIDs.isEmpty else {
            return []
        }

        let numbers = windowIDs.map { NSNumber(value: $0) } as CFArray
        return CGWindowListCreateDescriptionFromArray(numbers) as? [[String: Any]] ?? []
    }

    fileprivate func matchingWindowIDs(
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

    fileprivate func uniqueWindowIDs(_ windowIDs: [WindowID]) -> [WindowID] {
        var seen = Set<WindowID>()
        return windowIDs.filter { seen.insert($0).inserted }
    }

    fileprivate func isSwitcherWindow(
        _ window: [String: Any],
        ownedBy application: NSRunningApplication
    ) -> Bool {
        guard let layer = intValue(window[kCGWindowLayer as String]),
              layer == 0,
              let ownerPID = processIDValue(window[kCGWindowOwnerPID as String]),
              ownerPID == application.processIdentifier else {
            return false
        }

        if let alpha = cgFloatValue(window[kCGWindowAlpha as String]),
           alpha <= 0.05 {
            return false
        }

        guard let bounds = window[kCGWindowBounds as String] as? [String: Any] else {
            return false
        }
        guard let width = cgFloatValue(bounds["Width"]),
              let height = cgFloatValue(bounds["Height"]) else {
            return false
        }

        return width > 32 && height > 32
    }

    fileprivate func formattedSpaceLocations(_ spaceIDs: [SpaceID]) -> [String] {
        spaceIDs
            .compactMap { spaceLocation($0) }
            .sorted { lhs, rhs in
                if lhs.displayIndex != rhs.displayIndex {
                    return lhs.displayIndex < rhs.displayIndex
                }
                if lhs.desktopNumber != rhs.desktopNumber {
                    return lhs.desktopNumber < rhs.desktopNumber
                }
                return lhs.spaceID < rhs.spaceID
            }
            .map { $0.label }
            .reduce(into: [String]()) { result, label in
                if !result.contains(label) {
                    result.append(label)
                }
            }
    }

    fileprivate func summarizedSpaceLocations(_ locations: [String]) -> String {
        if locations.count <= 2 {
            return locations.joined(separator: ", ")
        }
        return "\(locations.prefix(2).joined(separator: ", ")) +\(locations.count - 2)"
    }

    fileprivate func spaceLocation(_ spaceID: SpaceID) -> (
        displayIndex: Int,
        desktopNumber: Int,
        spaceID: SpaceID,
        label: String
    )? {
        for (displayIndex, display) in displays.enumerated() {
            guard let desktopMap = desktopSpaceIDByDisplayID[display.id] else {
                continue
            }

            if let desktopNumber = desktopMap.first(where: { $0.value == spaceID })?.key {
                return (
                    displayIndex,
                    desktopNumber,
                    spaceID,
                    "\(monitorLabel(forDisplayAt: displayIndex)) D\(desktopNumber)"
                )
            }
        }

        if let managedDisplayIdentifier = try? spacesAPI.spaceDisplay(spaceID),
           let displayID = managedDisplayIDByDisplayID.first(where: { $0.value == managedDisplayIdentifier })?.key,
           let displayIndex = displays.firstIndex(where: { $0.id == displayID }) {
            return (
                displayIndex,
                Int.max,
                spaceID,
                "\(monitorLabel(forDisplayAt: displayIndex)) S\(spaceID)"
            )
        }

        return (Int.max, Int.max, spaceID, "S\(spaceID)")
    }

    func formatSpaceIDs(_ spaceIDs: [SpaceID]?) -> String {
        guard let spaceIDs else {
            return "unknown"
        }
        return "[\(spaceIDs.map(String.init).joined(separator: ", "))]"
    }

    fileprivate func uint32Value(_ value: Any?) -> UInt32? {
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
