import Foundation

enum LinkProcessState: Equatable {
    case notRunning
    case launching
    case running(LinkWindowSnapshot)
}

struct LinkWindowSnapshot: Equatable {
    /// Whether the running process has any normal window anywhere across all Spaces.
    /// `nil` means window enumeration was incomplete and the count is unknown.
    var hasAnyNormalWindow: Bool?
    /// Visible normal windows currently on-screen, or `nil` if visibility query failed.
    var visibleWindowIDs: Set<WindowID>?
    /// Known normal windows belonging to the target collection's Spaces.
    var collectionWindowIDs: Set<WindowID>
    var windowPresence: SwitcherCollectionWindowPresence
}

enum ColdLaunchURLStrategy: Equatable {
    /// Native macOS bundle supporting LaunchServices URL opening (`NSWorkspace.shared.open(_:withApplicationAt:)`).
    case workspaceOpenURLs(createsNewInstance: Bool)
    /// Parall launcher stub without `CFBundleURLTypes`; passes URLs via `OpenConfiguration.arguments`.
    case openApplicationWithArguments(createsNewInstance: Bool)
}

enum LinkDeliveryStep: Equatable {
    case coldLaunch(ColdLaunchURLStrategy)
    case awaitLaunchThenDeliver
    case deliverDirectToRunningProcess(activateApplication: Bool)
    case focusWindowThenDeliver(targetWindowIDs: Set<WindowID>, activateApplication: Bool)
    case createCollectionWindowThenDeliver
}

enum AppleEventDeliveryDecision: Equatable {
    case delivered
    case retryNotReady
    case processTerminated
    case notPermitted
    case unanswered
    case failed(OSStatus)
}

enum AutomationPermission: Equatable {
    case granted
    case denied
    /// macOS would show a dialog now.
    case undecided
}

enum LinkTransport: Equatable {
    /// Reaches one exact process and reports whether the link arrived.
    case appleEvent
    /// Needs no permission, but macOS picks the process.
    case workspace
    case askForPermission
    case unavailable
}

enum CollectionNewWindowMatchScope: Equatable {
    /// Strict collection-space match (used by App Switcher after switching Spaces).
    case collectionOnly
    /// Prefer target collection windows, accept newly visible windows on the active Space,
    /// and after a brief grace period accept any newly created normal window (e.g., from fullscreen).
    case collectionOrVisible
}

enum NewWindowCommandMethod: String, Equatable {
    case accessibilityMenuBar
    case privateShortcut
}

enum LinkDeliveryPipelinePolicy {
    static let appleEventPerAttemptTimeout: TimeInterval = 2.5
    static let appleEventDeliveryBudget: TimeInterval = 6.0
    static let launchReadinessTimeout: TimeInterval = 8.0
    static let windowFocusReadinessTimeout: TimeInterval = 0.55
    static let windowFocusPollInterval: TimeInterval = 0.025
    /// Long enough for a slow browser to open the first window, or it would end up with two.
    static let newWindowEscalationDelay: TimeInterval = 2
    static let anyNewWindowGraceDelay: TimeInterval = 0.35

    static func coldLaunchStrategy(
        isParallShortcut: Bool,
        hasSiblingProcessSharingBundle: Bool,
        requiresExactInstance: Bool
    ) -> ColdLaunchURLStrategy {
        let createsNewInstance = !isParallShortcut &&
            (hasSiblingProcessSharingBundle || requiresExactInstance)
        if isParallShortcut {
            return .openApplicationWithArguments(createsNewInstance: false)
        }
        return .workspaceOpenURLs(createsNewInstance: createsNewInstance)
    }

    static func plan(
        processState: LinkProcessState,
        usesCollectionWindows: Bool,
        isParallShortcut: Bool,
        hasSiblingProcessSharingBundle: Bool,
        requiresExactInstance: Bool
    ) -> LinkDeliveryStep {
        switch processState {
        case .notRunning:
            return .coldLaunch(
                coldLaunchStrategy(
                    isParallShortcut: isParallShortcut,
                    hasSiblingProcessSharingBundle: hasSiblingProcessSharingBundle,
                    requiresExactInstance: requiresExactInstance
                )
            )
        case .launching:
            return .awaitLaunchThenDeliver
        case let .running(snapshot):
            guard usesCollectionWindows else {
                return .deliverDirectToRunningProcess(activateApplication: true)
            }

            if let visibleWindowIDs = snapshot.visibleWindowIDs, !visibleWindowIDs.isEmpty {
                let preferred = CollectionWindowPolicy.preferredVisibleWindowIDs(
                    visibleWindowIDs: visibleWindowIDs,
                    collectionWindowIDs: snapshot.collectionWindowIDs
                )
                return .focusWindowThenDeliver(
                    targetWindowIDs: preferred,
                    activateApplication: true
                )
            }

            // A running browser with zero open windows anywhere naturally opens a clean
            // single-tab window on the active Space when receiving kAEGetURL directly.
            if snapshot.hasAnyNormalWindow == false {
                return .deliverDirectToRunningProcess(activateApplication: true)
            }

            let hasVisibleWindow = snapshot.visibleWindowIDs.map { !$0.isEmpty } ?? true
            let action = CollectionWindowPolicy.action(
                isEnabled: true,
                hasRunningApplication: true,
                windowPresence: snapshot.windowPresence,
                hasVisibleWindow: hasVisibleWindow,
                context: .linkRouting
            )
            switch action {
            case .reuseWindow:
                if !snapshot.collectionWindowIDs.isEmpty {
                    return .focusWindowThenDeliver(
                        targetWindowIDs: snapshot.collectionWindowIDs,
                        activateApplication: true
                    )
                }
                return .deliverDirectToRunningProcess(activateApplication: true)
            case .createWindow:
                return .createCollectionWindowThenDeliver
            case .launchApplication:
                return .coldLaunch(
                    coldLaunchStrategy(
                        isParallShortcut: isParallShortcut,
                        hasSiblingProcessSharingBundle: hasSiblingProcessSharingBundle,
                        requiresExactInstance: requiresExactInstance
                    )
                )
            case .standardApplication:
                return .deliverDirectToRunningProcess(activateApplication: true)
            }
        }
    }

    /// A link must not wait for a permission dialog. So macOS only asks if the link would otherwise end up
    /// in the wrong copy of an app.
    static func transport(
        permission: AutomationPermission,
        canUseWorkspace: Bool,
        isOnlyCopy: Bool
    ) -> LinkTransport {
        switch permission {
        case .granted:
            return .appleEvent
        case .denied:
            return canUseWorkspace ? .workspace : .unavailable
        case .undecided:
            return canUseWorkspace && isOnlyCopy ? .workspace : .askForPermission
        }
    }

    static func classifyAppleEventStatus(
        transportStatus: OSStatus,
        replyErrorNumber: OSStatus?,
        isTerminated: Bool,
        isFinishedLaunching: Bool
    ) -> AppleEventDeliveryDecision {
        let effectiveStatus: OSStatus
        if transportStatus != 0 {
            effectiveStatus = transportStatus
        } else if let replyErrorNumber, replyErrorNumber != 0 {
            effectiveStatus = replyErrorNumber
        } else {
            return .delivered
        }

        if isTerminated || effectiveStatus == -600 {
            return .processTerminated
        }
        switch effectiveStatus {
        case -1708, -609:
            // errAEEventNotHandled (-1708) or connectionInvalid (-609):
            // target process has not registered its URL handler yet or is still starting.
            return .retryNotReady
        case -1743, -1744:
            // errAEEventNotPermitted (-1743), errAEEventWouldRequireUserConsent (-1744):
            // the user has withdrawn the permission in the meantime.
            return .notPermitted
        case -1712:
            // errAETimeout (-1712): a launched app has the link in its queue.
            return isFinishedLaunching ? .unanswered : .retryNotReady
        default:
            return .failed(effectiveStatus)
        }
    }

    static func appleEventRetryDelay(attempt: Int) -> TimeInterval {
        switch attempt {
        case ...0:
            return 0.06
        case 1:
            return 0.10
        case 2:
            return 0.16
        case 3:
            return 0.22
        default:
            return 0.30
        }
    }

    static func selectNewWindowIDs(
        existingWindowIDs: Set<WindowID>,
        collectionWindowIDs: Set<WindowID>,
        visibleWindowIDs: Set<WindowID>,
        allWindowIDs: Set<WindowID>,
        matchScope: CollectionNewWindowMatchScope,
        elapsed: TimeInterval
    ) -> Set<WindowID> {
        let collectionNew = collectionWindowIDs.subtracting(existingWindowIDs)
        if !collectionNew.isEmpty {
            return collectionNew
        }
        guard matchScope == .collectionOrVisible else {
            return []
        }

        let visibleNew = visibleWindowIDs.subtracting(existingWindowIDs)
        if !visibleNew.isEmpty {
            return visibleNew
        }
        if elapsed >= anyNewWindowGraceDelay {
            return allWindowIDs.subtracting(existingWindowIDs)
        }
        return []
    }

    static func pollInterval(elapsed: TimeInterval) -> TimeInterval {
        elapsed < 0.6 ? 0.035 : 0.075
    }

    static func shouldEscalateNewWindowCommand(
        primaryMethod: NewWindowCommandMethod,
        hasEscalated: Bool,
        elapsed: TimeInterval
    ) -> Bool {
        primaryMethod == .accessibilityMenuBar &&
            !hasEscalated &&
            elapsed >= newWindowEscalationDelay
    }
}

enum ApplicationMenuCommandPolicy {
    // Carbon HIToolbox Menus.h modifier bit flags used by AXMenuItemCmdModifiers.
    static let menuNoModifiers = 0
    static let menuShiftModifier = 1 << 0
    static let menuOptionModifier = 1 << 1
    static let menuControlModifier = 1 << 2
    static let menuNoCommandModifier = 1 << 3

    private static let exactNewWindowTitles: Set<String> = [
        "new window",
        "new browser window",
        "new finder window",
        "neues fenster",
        "neues browser-fenster",
        "neues finder-fenster",
        "nouvelle fenêtre",
        "nueva ventana",
        "nuova finestra",
        "新規ウインドウ",
        "新規ウィンドウ"
    ]

    private static let excludedTitleTokens: [String] = [
        "private",
        "incognito",
        "inprivate",
        "privat",
        "guest",
        "tor",
        "profile",
        "container",
        "プライベート",
        "シークレット"
    ]

    static func isNewWindowMenuItem(
        title: String?,
        commandChar: String?,
        commandModifiers: Int?,
        enabled: Bool?,
        expectedShortcut: CollectionWindowShortcut
    ) -> Bool {
        if enabled == false {
            return false
        }

        let normalizedTitle = (title ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "…", with: "")
            .replacingOccurrences(of: "...", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if excludedTitleTokens.contains(where: { normalizedTitle.contains($0) }) {
            return false
        }

        if let commandChar,
           commandChar.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "N" {
            let modifiers = commandModifiers ?? menuNoModifiers
            let expectedModifiers = expectedShortcut == .commandShiftN
                ? menuShiftModifier
                : menuNoModifiers
            if modifiers == expectedModifiers {
                return true
            }
        }

        return exactNewWindowTitles.contains(normalizedTitle)
    }
}
