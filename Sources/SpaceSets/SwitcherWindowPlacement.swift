import AppKit
import CoreGraphics
import Foundation

struct SwitcherWindowPlacementResult {
    let applicationName: String
    var inspectedWindowIDs: [WindowID] = []
    var readyWindowCount = 0
    var ignoredWindows: [String] = []
    var attemptedMoves = 0
    var completedMoves = 0
    var failedMoves: [String] = []

    var canActivateWithoutDesktopJump: Bool {
        failedMoves.isEmpty || readyWindowCount > 0
    }

    var firstFailure: String? {
        failedMoves.first
    }
}

private enum SwitcherWindowMoveOutcome {
    case notNeeded
    case moved
    case ignored(String)
    case failed(String)
}

extension AppDelegate {
    @discardableResult
    func activateApplicationForSwitcher(
        _ application: NSRunningApplication,
        updateStatusOnFailure: Bool = false
    ) -> Bool {
        let placement = prepareApplicationForSwitcherPreview(application)
        guard placement.canActivateWithoutDesktopJump else {
            let details = placement.failedMoves.prefix(2).joined(separator: " ")
            PlacementDiagnostics.append(
                "ACTIVATE skip app=\(placement.applicationName) ready=\(placement.readyWindowCount) attempted=\(placement.attemptedMoves) completed=\(placement.completedMoves) ignored=\(placement.ignoredWindows) failed=\(placement.failedMoves)"
            )
            NSLog(
                "SpaceSets skipped activating \(placement.applicationName) to avoid switching desktops. \(details)"
            )
            if updateStatusOnFailure {
                let suffix = placement.firstFailure.map { " \($0)" } ?? ""
                setStatus(
                    "Could not move \(placement.applicationName) into this collection; not activating to avoid switching desktops.\(suffix)",
                    isError: true
                )
            }
            return false
        }

        let activated = application.activate(options: [.activateAllWindows])
        PlacementDiagnostics.append(
            "ACTIVATE app=\(placement.applicationName) activated=\(activated) ready=\(placement.readyWindowCount) attempted=\(placement.attemptedMoves) completed=\(placement.completedMoves) ignored=\(placement.ignoredWindows) failed=\(placement.failedMoves)"
        )
        return activated
    }

    func prepareApplicationForSwitcherPreview(_ application: NSRunningApplication) -> SwitcherWindowPlacementResult {
        var result = SwitcherWindowPlacementResult(applicationName: switcherAppName(for: application))
        guard let configuration = selectedSwitcherConfiguration else {
            return result
        }

        if desktopSpaceIDByDisplayID.isEmpty || managedDisplayIDByDisplayID.isEmpty {
            refreshDesktopSpaceCache()
        }

        let targetSpaces = selectedCollectionTargetSpaceIDs()
        guard !targetSpaces.isEmpty else {
            return result
        }

        result.inspectedWindowIDs = windowIDs(for: application)
        for windowID in result.inspectedWindowIDs {
            switch moveWindowToSelectedCollectionSpaceIfNeeded(
                windowID: windowID,
                configuration: configuration,
                targetSpaces: targetSpaces
            ) {
            case .notNeeded:
                result.readyWindowCount += 1
            case .moved:
                result.readyWindowCount += 1
                result.attemptedMoves += 1
                result.completedMoves += 1
            case .ignored(let message):
                result.ignoredWindows.append(message)
            case .failed(let message):
                result.attemptedMoves += 1
                result.failedMoves.append(message)
            }
        }

        if !result.failedMoves.isEmpty || !result.ignoredWindows.isEmpty {
            PlacementDiagnostics.append(
                "SUMMARY app=\(result.applicationName) inspected=\(result.inspectedWindowIDs) ready=\(result.readyWindowCount) attempted=\(result.attemptedMoves) completed=\(result.completedMoves) ignored=\(result.ignoredWindows) failed=\(result.failedMoves)"
            )
            NSLog(
                "SpaceSets placement for \(result.applicationName): inspected=\(result.inspectedWindowIDs), ready=\(result.readyWindowCount), completed=\(result.completedMoves), ignored=\(result.ignoredWindows), failed=\(result.failedMoves)"
            )
        } else {
            PlacementDiagnostics.append(
                "SUMMARY app=\(result.applicationName) inspected=\(result.inspectedWindowIDs) ready=\(result.readyWindowCount) attempted=\(result.attemptedMoves) completed=\(result.completedMoves)"
            )
        }

        return result
    }

    fileprivate func moveWindowToSelectedCollectionSpaceIfNeeded(
        windowID: WindowID,
        configuration: DesktopConfiguration,
        targetSpaces: Set<SpaceID>
    ) -> SwitcherWindowMoveOutcome {
        do {
            let currentSpaceIDs = try spacesAPI.windowSpaces(windowID)
            let currentSpaceIDSet = Set(currentSpaceIDs)

            guard !currentSpaceIDs.isEmpty else {
                PlacementDiagnostics.append("IGNORE \(windowSummary(windowID)) reason=no-window-spaces")
                return .ignored("Window \(windowID) did not report any spaces.")
            }

            guard currentSpaceIDSet.isDisjoint(with: targetSpaces) else {
                PlacementDiagnostics.append(
                    "READY \(windowSummary(windowID)) spaces=\(formatSpaceIDs(currentSpaceIDs)) targetSpaces=\(formatSpaceIDs(Array(targetSpaces).sorted()))"
                )
                return .notNeeded
            }

            guard let targetSpaceID = targetSpaceID(
                    forWindowCurrentSpaceIDs: currentSpaceIDs,
                    configuration: configuration
            ) else {
                PlacementDiagnostics.append(
                    "FAIL \(windowSummary(windowID)) reason=no-same-display-target spaces=\(formatSpaceIDs(currentSpaceIDs)) targetSpaces=\(formatSpaceIDs(Array(targetSpaces).sorted())) configuration=\(configuration.name)"
                )
                return .failed(
                    "Window \(windowID) is on spaces \(formatSpaceIDs(currentSpaceIDs)), but no same-display target space was found."
                )
            }

            PlacementDiagnostics.append(
                "MOVE request \(windowSummary(windowID)) from=\(formatSpaceIDs(currentSpaceIDs)) target=\(targetSpaceID) configuration=\(configuration.name)"
            )
            NSLog(
                "SpaceSets moving window \(windowID) from spaces \(formatSpaceIDs(currentSpaceIDs)) to space \(targetSpaceID)."
            )
            do {
                if let yabaiResult = try YabaiWindowMover.moveWindow(
                    windowID: windowID,
                    targetSpaceID: targetSpaceID,
                    targetDesktopNumber: desktopNumber(forSpaceID: targetSpaceID)
                ) {
                    let yabaiVerifiedSpaceIDs = waitForWindow(windowID, toReach: targetSpaceID)
                    if yabaiVerifiedSpaceIDs?.contains(targetSpaceID) == true {
                        PlacementDiagnostics.append(
                            "MOVE yabai verified \(windowSummary(windowID)) selector=\(yabaiResult.selector) target=\(targetSpaceID) after=\(formatSpaceIDs(yabaiVerifiedSpaceIDs)) output=\"\(yabaiResult.output)\""
                        )
                        return .moved
                    }

                    PlacementDiagnostics.append(
                        "MOVE yabai submitted but not verified \(windowSummary(windowID)) selector=\(yabaiResult.selector) target=\(targetSpaceID) after=\(formatSpaceIDs(yabaiVerifiedSpaceIDs)); trying in-process SkyLight"
                    )
                }
            } catch {
                PlacementDiagnostics.append(
                    "MOVE yabai failed \(windowSummary(windowID)) target=\(targetSpaceID) error=\(error.localizedDescription); trying in-process SkyLight"
                )
            }

            try spacesAPI.moveWindowToSpace(windowID: windowID, spaceID: targetSpaceID)
            let verifiedSpaceIDs = waitForWindow(windowID, toReach: targetSpaceID)
            guard verifiedSpaceIDs?.contains(targetSpaceID) == true else {
                PlacementDiagnostics.append(
                    "FAIL \(windowSummary(windowID)) reason=verify-failed target=\(targetSpaceID) after=\(formatSpaceIDs(verifiedSpaceIDs))"
                )
                return .failed(
                    "Window \(windowID) move to space \(targetSpaceID) did not verify; spaces now \(formatSpaceIDs(verifiedSpaceIDs))."
                )
            }

            PlacementDiagnostics.append(
                "MOVE verified \(windowSummary(windowID)) target=\(targetSpaceID) after=\(formatSpaceIDs(verifiedSpaceIDs))"
            )
            return .moved
        } catch {
            PlacementDiagnostics.append("FAIL \(windowSummary(windowID)) reason=throw error=\(error.localizedDescription)")
            return .failed("Window \(windowID) move failed: \(error.localizedDescription)")
        }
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

    fileprivate func windowSummary(_ windowID: WindowID) -> String {
        guard let window = windowDescriptions(for: [windowID]).first else {
            return "window=\(windowID) description=unavailable"
        }

        let owner = window[kCGWindowOwnerName as String] as? String ?? "unknown"
        let title = window[kCGWindowName as String] as? String ?? ""
        let pid = processIDValue(window[kCGWindowOwnerPID as String]).map(String.init) ?? "unknown"
        let layer = intValue(window[kCGWindowLayer as String]).map(String.init) ?? "unknown"
        let alpha = cgFloatValue(window[kCGWindowAlpha as String]).map { String(format: "%.2f", Double($0)) } ?? "unknown"
        let boundsSummary: String
        if let bounds = window[kCGWindowBounds as String] as? [String: Any],
           let x = cgFloatValue(bounds["X"]),
           let y = cgFloatValue(bounds["Y"]),
           let width = cgFloatValue(bounds["Width"]),
           let height = cgFloatValue(bounds["Height"]) {
            boundsSummary = "\(Int(x)),\(Int(y)),\(Int(width))x\(Int(height))"
        } else {
            boundsSummary = "unknown"
        }

        return "window=\(windowID) owner=\(owner) pid=\(pid) title=\"\(title)\" layer=\(layer) alpha=\(alpha) bounds=\(boundsSummary)"
    }

    fileprivate func desktopNumber(forSpaceID spaceID: SpaceID) -> Int? {
        for desktopMap in desktopSpaceIDByDisplayID.values {
            if let match = desktopMap.first(where: { $0.value == spaceID }) {
                return match.key
            }
        }
        return nil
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
