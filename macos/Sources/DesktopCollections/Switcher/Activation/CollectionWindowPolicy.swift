import Foundation

enum CollectionWindowAction: Equatable {
    case standardApplication
    case launchApplication
    case createWindow
    case reuseWindow
}

enum CollectionWindowShortcut: Equatable {
    case commandN
    case commandShiftN
}

enum CollectionWindowActivationContext {
    case appSwitcher
    case linkRouting
}

struct CollectionFullscreenTargetPlan: Equatable {
    var fullscreenSpaceIDByDisplayID: [String: SpaceID]
    var fullscreenWindowIDs: Set<WindowID>
    var allFullscreenSpaceIDs: Set<SpaceID>

    static let empty = CollectionFullscreenTargetPlan(
        fullscreenSpaceIDByDisplayID: [:],
        fullscreenWindowIDs: [],
        allFullscreenSpaceIDs: []
    )

    var prefersFullscreenSpaces: Bool {
        !fullscreenSpaceIDByDisplayID.isEmpty
    }
}

enum CollectionWindowPolicy {
    static func action(
        isEnabled: Bool,
        hasRunningApplication: Bool,
        windowPresence: SwitcherCollectionWindowPresence,
        hasVisibleWindow: Bool,
        context: CollectionWindowActivationContext
    ) -> CollectionWindowAction {
        guard isEnabled else {
            return .standardApplication
        }
        guard hasRunningApplication else {
            return .launchApplication
        }

        switch windowPresence {
        case .present:
            return .reuseWindow
        case .absent:
            return context == .linkRouting && hasVisibleWindow ? .reuseWindow : .createWindow
        case .unknown:
            return hasVisibleWindow ? .reuseWindow : .createWindow
        }
    }

    static func preferredVisibleWindowIDs(
        visibleWindowIDs: Set<WindowID>,
        collectionWindowIDs: Set<WindowID>
    ) -> Set<WindowID> {
        let visibleCollectionWindowIDs = visibleWindowIDs.intersection(collectionWindowIDs)
        return visibleCollectionWindowIDs.isEmpty ? visibleWindowIDs : visibleCollectionWindowIDs
    }

    static func continuesAfterConfigurationTimeout(_ action: CollectionWindowAction) -> Bool {
        switch action {
        case .launchApplication, .createWindow, .reuseWindow:
            // Creation still has its own target-collection window poll before it reports success.
            return true
        case .standardApplication:
            return false
        }
    }

    static func newWindowShortcut(
        bundleIdentifier: String?,
        appName: String
    ) -> CollectionWindowShortcut {
        let identifier = bundleIdentifier?.lowercased() ?? ""
        let name = appName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isVisualStudioCode = identifier.contains("vscode") ||
            identifier.contains("vscodium") ||
            identifier.contains("todesktop.230313mzl4w4u92") ||
            name == "code" ||
            name.hasPrefix("visual studio code") ||
            name == "vscodium" ||
            name == "cursor"
        return isVisualStudioCode ? .commandShiftN : .commandN
    }

    static func placementStatus(
        from status: SwitcherAppPlacementStatus,
        appName: String,
        collectionName: String
    ) -> SwitcherAppPlacementStatus {
        guard status.isMisplaced else {
            return status
        }

        let currentLocations = status.note.components(separatedBy: "\n").first ?? "Desktop unknown"
        return SwitcherAppPlacementStatus(
            isMisplaced: false,
            note: "Running",
            detail: "\(appName) already has a window on \(currentLocations), but not in \(collectionName). Activating it creates a window in this collection."
        )
    }

    static func fullscreenTargetPlan(
        displays: [DisplayInfo],
        configuration: DesktopConfiguration,
        desktopSpaceIDByDisplayID: [String: [Int: SpaceID]],
        knownWindows: SwitcherKnownWindows
    ) -> CollectionFullscreenTargetPlan {
        var fullscreenSpaceIDByDisplayID: [String: SpaceID] = [:]
        var fullscreenWindowIDs: Set<WindowID> = []
        var allFullscreenSpaceIDs: Set<SpaceID> = []

        for display in displays {
            guard let desktopNumber = configuration.assignments[display.id],
                  let expectedSpaceID = desktopSpaceIDByDisplayID[display.id]?[desktopNumber] else {
                continue
            }

            var displayRegularWindows: Set<WindowID> = []
            var displayFullscreenWindows: Set<WindowID> = []
            var displayFullscreenSpaces: Set<SpaceID> = []

            for windowID in knownWindows.ids {
                guard let effectiveSpaces = knownWindows.spaceIDsByWindowID[windowID],
                      effectiveSpaces.contains(expectedSpaceID) else {
                    continue
                }
                let fsSpaces = knownWindows.fullscreenSpaceIDsByWindowID[windowID] ?? []
                if fsSpaces.isEmpty {
                    displayRegularWindows.insert(windowID)
                } else {
                    displayFullscreenWindows.insert(windowID)
                    displayFullscreenSpaces.formUnion(fsSpaces)
                }
            }

            allFullscreenSpaceIDs.formUnion(displayFullscreenSpaces)
            if displayRegularWindows.isEmpty,
               let targetFullscreenSpace = displayFullscreenSpaces.min() {
                fullscreenSpaceIDByDisplayID[display.id] = targetFullscreenSpace
                fullscreenWindowIDs.formUnion(displayFullscreenWindows)
            }
        }

        return CollectionFullscreenTargetPlan(
            fullscreenSpaceIDByDisplayID: fullscreenSpaceIDByDisplayID,
            fullscreenWindowIDs: fullscreenWindowIDs,
            allFullscreenSpaceIDs: allFullscreenSpaceIDs
        )
    }

    static func displaysToSwitch(
        displays: [DisplayInfo],
        configuration: DesktopConfiguration,
        activeSpaces: [String: SpaceID]?,
        managedDisplayIDByDisplayID: [String: String],
        desktopSpaceIDByDisplayID: [String: [Int: SpaceID]],
        allowedFullscreenSpaceIDs: Set<SpaceID>,
        targetFullscreenSpaceIDByDisplayID: [String: SpaceID] = [:],
        originUserSpaceForFullscreenSpace: (SpaceID) -> SpaceID?
    ) -> [DisplayInfo] {
        guard !allowedFullscreenSpaceIDs.isEmpty || !targetFullscreenSpaceIDByDisplayID.isEmpty else {
            return displays
        }
        return displays.filter { display in
            if targetFullscreenSpaceIDByDisplayID[display.id] != nil {
                return false
            }
            guard let activeSpaces else {
                return true
            }
            return !isDisplayOnAllowedFullscreenSpace(
                display,
                configuration: configuration,
                activeSpaces: activeSpaces,
                managedDisplayIDByDisplayID: managedDisplayIDByDisplayID,
                desktopSpaceIDByDisplayID: desktopSpaceIDByDisplayID,
                allowedFullscreenSpaceIDs: allowedFullscreenSpaceIDs,
                originUserSpaceForFullscreenSpace: originUserSpaceForFullscreenSpace
            )
        }
    }

    static func isConfigurationActive(
        displays: [DisplayInfo],
        configuration: DesktopConfiguration,
        activeSpaces: [String: SpaceID],
        managedDisplayIDByDisplayID: [String: String],
        desktopSpaceIDByDisplayID: [String: [Int: SpaceID]],
        allowedFullscreenSpaceIDs: Set<SpaceID> = [],
        targetFullscreenSpaceIDByDisplayID: [String: SpaceID] = [:],
        originUserSpaceForFullscreenSpace: (SpaceID) -> SpaceID? = { _ in nil }
    ) -> Bool {
        displays.allSatisfy { display in
            guard let managedDisplayID = managedDisplayIDByDisplayID[display.id],
                  let activeSpaceID = activeSpaces[managedDisplayID] else {
                return false
            }
            if let targetFullscreenSpaceID = targetFullscreenSpaceIDByDisplayID[display.id] {
                return activeSpaceID == targetFullscreenSpaceID
            }
            guard let desktopNumber = configuration.assignments[display.id],
                  let expectedSpaceID = desktopSpaceIDByDisplayID[display.id]?[desktopNumber] else {
                return false
            }
            if activeSpaceID == expectedSpaceID {
                return true
            }
            return allowedFullscreenSpaceIDs.contains(activeSpaceID) &&
                originUserSpaceForFullscreenSpace(activeSpaceID) == expectedSpaceID
        }
    }

    private static func isDisplayOnAllowedFullscreenSpace(
        _ display: DisplayInfo,
        configuration: DesktopConfiguration,
        activeSpaces: [String: SpaceID],
        managedDisplayIDByDisplayID: [String: String],
        desktopSpaceIDByDisplayID: [String: [Int: SpaceID]],
        allowedFullscreenSpaceIDs: Set<SpaceID>,
        originUserSpaceForFullscreenSpace: (SpaceID) -> SpaceID?
    ) -> Bool {
        guard let desktopNumber = configuration.assignments[display.id],
              let expectedSpaceID = desktopSpaceIDByDisplayID[display.id]?[desktopNumber],
              let managedDisplayID = managedDisplayIDByDisplayID[display.id],
              let activeSpaceID = activeSpaces[managedDisplayID] else {
            return false
        }
        return allowedFullscreenSpaceIDs.contains(activeSpaceID) &&
            originUserSpaceForFullscreenSpace(activeSpaceID) == expectedSpaceID
    }
}
