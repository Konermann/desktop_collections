import AppKit
import CoreGraphics
import Foundation

struct SwitcherAppPlacementStatus {
    var isMisplaced: Bool
    var note: String
    var detail: String
}

extension AppDelegate {
    func switcherPlacementStatus(
        for application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus {
        if desktopSpaceIDByDisplayID.isEmpty || managedDisplayIDByDisplayID.isEmpty {
            refreshDesktopSpaceCache()
        }

        let expectedSpaceIDs = targetSpaceIDs(for: configuration)
        guard !expectedSpaceIDs.isEmpty else {
            return SwitcherAppPlacementStatus(
                isMisplaced: false,
                note: "No desktop map",
                detail: "SpaceSets could not map this collection to native Space IDs."
            )
        }

        var knownSpaceIDs = Set<SpaceID>()
        var hasWindowInExpectedCollection = false
        var managedWindowCount = 0

        for windowID in windowIDs(for: application) {
            guard let spaceIDs = try? spacesAPI.windowSpaces(windowID),
                  !spaceIDs.isEmpty else {
                continue
            }

            managedWindowCount += 1
            let windowSpaceSet = Set(spaceIDs)
            knownSpaceIDs.formUnion(windowSpaceSet)
            if !windowSpaceSet.isDisjoint(with: expectedSpaceIDs) {
                hasWindowInExpectedCollection = true
            }
        }

        let locations = formattedSpaceLocations(Array(knownSpaceIDs))
        let expectedLocations = formattedSpaceLocations(Array(expectedSpaceIDs))
        let note: String
        if locations.isEmpty {
            note = "Desktop unknown"
        } else if locations.count <= 2 {
            note = locations.joined(separator: ", ")
        } else {
            note = "\(locations.prefix(2).joined(separator: ", ")) +\(locations.count - 2)"
        }

        let isMisplaced = managedWindowCount > 0 && !hasWindowInExpectedCollection
        let detail: String
        if locations.isEmpty {
            detail = "\(switcherAppName(for: application)): no Space-managed windows reported. Expected \(expectedLocations.joined(separator: ", "))."
        } else if isMisplaced {
            detail = "\(switcherAppName(for: application)) is on \(locations.joined(separator: ", ")); expected \(expectedLocations.joined(separator: ", "))."
        } else {
            detail = "\(switcherAppName(for: application)) is on \(locations.joined(separator: ", ")). Expected \(expectedLocations.joined(separator: ", "))."
        }

        return SwitcherAppPlacementStatus(
            isMisplaced: isMisplaced,
            note: note,
            detail: detail
        )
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
                    "\(shortDisplayName(display.name)) D\(desktopNumber)"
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
                "\(shortDisplayName(displays[displayIndex].name)) S\(spaceID)"
            )
        }

        return (Int.max, Int.max, spaceID, "S\(spaceID)")
    }

    fileprivate func shortDisplayName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "Display"
        }
        return trimmed
            .replacingOccurrences(of: "Built-in ", with: "")
            .replacingOccurrences(of: " Display", with: "")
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
