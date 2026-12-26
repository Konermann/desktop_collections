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
    /// Known normal windows that belong to other collections only, so a link must not end up in them.
    var otherCollectionWindowIDs: Set<WindowID> = []
    var windowPresence: SwitcherCollectionWindowPresence
}

/// How an app that does not run yet gets its links.
enum LinkLaunchStrategy: Equatable {
    /// macOS starts the app and hands it the links.
    case openLinks(createsNewInstance: Bool)
    /// A copy made with Parall declares no link types, so macOS does not hand it any. Browsers read them
    /// from their arguments.
    case arguments
    /// Other copies get their links once they run.
    case startThenDeliver
}

enum LinkDeliveryStep: Equatable {
    case launch
    /// Waits until the app has started.
    case deliver
    case focusWindowThenDeliver(targetWindowIDs: Set<WindowID>)
    case createCollectionWindowThenDeliver
    /// Another collection is on the screen, for example because the link had to wait or on a second display.
    case switchToCollectionThenDeliver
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
    /// Needs no permission, but macOS finds the process by its app.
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
    /// For an app that macOS cannot keep the link for. Even a slow one should not lose it.
    static let longestLaunch: TimeInterval = 60
    /// Until the process of a copy made with Parall must have appeared.
    static let copyStartTimeout: TimeInterval = 15
    static let windowFocusReadinessTimeout: TimeInterval = 0.55
    static let windowFocusPollInterval: TimeInterval = 0.025
    /// Long enough for a slow browser to open the first window, or it would end up with two.
    static let newWindowEscalationDelay: TimeInterval = 2
    static let anyNewWindowGraceDelay: TimeInterval = 0.35

    /// - Parameter hasRunningCopy: Whether a copy made with Parall uses the same bundle. macOS would hand the
    ///   link to it instead of starting this app.
    static func launchStrategy(
        isParallShortcut: Bool,
        isBrowser: Bool,
        hasRunningCopy: Bool,
        requiresExactInstance: Bool
    ) -> LinkLaunchStrategy {
        guard isParallShortcut else {
            return .openLinks(createsNewInstance: hasRunningCopy || requiresExactInstance)
        }
        return isBrowser ? .arguments : .startThenDeliver
    }

    /// - Parameter showsOtherCollection: Whether a new window could end up in another collection.
    static func plan(
        processState: LinkProcessState,
        usesCollectionWindows: Bool,
        showsOtherCollection: Bool
    ) -> LinkDeliveryStep {
        switch processState {
        case .notRunning:
            return usesCollectionWindows && showsOtherCollection ? .switchToCollectionThenDeliver : .launch
        case .launching:
            return .deliver
        case let .running(snapshot):
            guard usesCollectionWindows else {
                return .deliver
            }

            let usableWindowIDs = snapshot.visibleWindowIDs?.subtracting(snapshot.otherCollectionWindowIDs)
            if let usableWindowIDs, !usableWindowIDs.isEmpty {
                return .focusWindowThenDeliver(
                    targetWindowIDs: CollectionWindowPolicy.preferredVisibleWindowIDs(
                        visibleWindowIDs: usableWindowIDs,
                        collectionWindowIDs: snapshot.collectionWindowIDs
                    )
                )
            }
            if showsOtherCollection {
                return .switchToCollectionThenDeliver
            }

            // A running browser with zero open windows anywhere naturally opens a clean
            // single-tab window on the active Space when receiving kAEGetURL directly.
            if snapshot.hasAnyNormalWindow == false {
                return .deliver
            }

            let action = CollectionWindowPolicy.action(
                isEnabled: true,
                hasRunningApplication: true,
                windowPresence: snapshot.windowPresence,
                hasVisibleWindow: usableWindowIDs == nil,
                context: .linkRouting
            )
            switch action {
            case .reuseWindow where !snapshot.collectionWindowIDs.isEmpty:
                return .focusWindowThenDeliver(targetWindowIDs: snapshot.collectionWindowIDs)
            case .createWindow:
                return .createCollectionWindowThenDeliver
            case .reuseWindow, .launchApplication, .standardApplication:
                return .deliver
            }
        }
    }

    /// A link must not wait for a permission dialog. So macOS only asks if nothing else leads to the right
    /// copy of an app.
    ///
    /// - Parameter canUseWorkspace: Whether macOS can tell the process by its app alone. A link that ends up
    ///   in the wrong copy, and so in the wrong profile, is worse than one that opens in the previous browser.
    static func transport(permission: AutomationPermission, canUseWorkspace: Bool) -> LinkTransport {
        switch permission {
        case .granted:
            return .appleEvent
        case .denied:
            return canUseWorkspace ? .workspace : .unavailable
        case .undecided:
            return canUseWorkspace ? .workspace : .askForPermission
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
