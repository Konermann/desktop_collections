import Foundation

enum SpacesCommandReliability: String {
    case available
    case experimental
    case knownIssue
    case unavailable

    var title: String {
        switch self {
        case .available:
            return "Available"
        case .experimental:
            return "Experimental"
        case .knownIssue:
            return "Known Issue"
        case .unavailable:
            return "Unavailable"
        }
    }
}

struct SpacesCommandCapability: Equatable {
    let reliability: SpacesCommandReliability
    let detail: String

    var isEnabled: Bool {
        reliability != .unavailable
    }
}

struct SpacesAPICapabilities: Equatable {
    let managedSpaces: Bool
    let focusedSpace: Bool
    let windowListing: Bool
    let windowSpaces: Bool
    let windowMovement: Bool
    let dockNotifications: Bool

    static let unavailable = SpacesAPICapabilities(
        managedSpaces: false,
        focusedSpace: false,
        windowListing: false,
        windowSpaces: false,
        windowMovement: false,
        dockNotifications: false
    )
}

enum SpacesCommandCapabilityCatalog {
    static func capability(
        for command: SpacesCommand,
        api: SpacesAPICapabilities,
        accessibilityTrusted: Bool,
        macOSMajorVersion: Int
    ) -> SpacesCommandCapability {
        switch command {
        case .screensHaveSeparateSpaces, .placementLog, .saveMissionControlWaitTime:
            return available("Uses a public macOS API or local Desktop Collections data.")
        case .startWatcher, .stopWatcher:
            return available("Uses the public active-space notification; reported IDs still depend on a private API.")
        case .refresh, .dataManagedDisplaySpaces, .spacesForScreen, .activeSpaceOnScreen,
             .activeSpaces, .allSpaces, .spaceDisplay, .spaceType:
            return privateRead(
                api.managedSpaces,
                missing: "SLSCopyManagedDisplaySpaces is not available on this macOS version."
            )
        case .focusedSpace:
            return privateRead(
                api.focusedSpace,
                missing: "SLSGetActiveSpace is not available on this macOS version."
            )
        case .windowsForSpace:
            guard api.windowListing else {
                return unavailable("SLSCopyWindowsWithOptionsAndTags is not available on this macOS version.")
            }
            return experimental(
                "Returns WindowServer surfaces as well as app windows. Desktop Collections adds app and title metadata, but auxiliary windows remain in the result."
            )
        case .windowSpaces:
            return privateRead(
                api.windowSpaces,
                missing: "SLSCopySpacesForWindows is not available on this macOS version."
            )
        case .moveWindowToSpace:
            guard api.windowMovement else {
                return unavailable("The private window-movement symbols are not available on this macOS version.")
            }
            return SpacesCommandCapability(
                reliability: .knownIssue,
                detail: "Native Space movement from a normal app process is unreliable on current macOS releases. Desktop Collections verifies the reported destination after submitting the move."
            )
        case .toggleLaunchPad:
            guard macOSMajorVersion < 26 else {
                return unavailable("Launchpad was removed in macOS 26, so the Dock notification no longer has a target.")
            }
            return dockNotification(api.dockNotifications)
        case .toggleShowDesktop, .toggleMissionControl, .toggleAppExpose:
            return dockNotification(api.dockNotifications)
        case .openMissionControl, .closeMissionControl, .dataMissionControlAXUIElementData,
             .missionControlSpaceNames, .addSpaceToScreen, .gotoSpace, .removeSpace:
            guard api.dockNotifications else {
                return unavailable("CoreDockSendNotification is not available on this macOS version.")
            }
            guard accessibilityTrusted else {
                return unavailable("Accessibility permission is required for Dock and Mission Control automation.")
            }
            return experimental(
                "Automates Mission Control through private Dock Accessibility elements. Element names and timing can change between macOS releases."
            )
        }
    }

    private static func available(_ detail: String) -> SpacesCommandCapability {
        SpacesCommandCapability(reliability: .available, detail: detail)
    }

    private static func experimental(_ detail: String) -> SpacesCommandCapability {
        SpacesCommandCapability(reliability: .experimental, detail: detail)
    }

    private static func unavailable(_ detail: String) -> SpacesCommandCapability {
        SpacesCommandCapability(reliability: .unavailable, detail: detail)
    }

    private static func privateRead(_ isAvailable: Bool, missing: String) -> SpacesCommandCapability {
        guard isAvailable else {
            return unavailable(missing)
        }
        return experimental("Uses undocumented SkyLight data. The private symbol is present on this Mac, but Apple can change its behavior.")
    }

    private static func dockNotification(_ isAvailable: Bool) -> SpacesCommandCapability {
        guard isAvailable else {
            return unavailable("CoreDockSendNotification is not available on this macOS version.")
        }
        return experimental("Sends an undocumented notification directly to Dock.")
    }
}
