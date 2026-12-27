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
    case openLinks
    /// A copy made with Parall declares no link types, so macOS does not hand it any. Browsers read them
    /// from their arguments, and pass them on if they already run.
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
    /// Many apps open a file without confirming it, and the next link would have to wait.
    static let fileConfirmationTimeout: TimeInterval = 0.5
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

    static func launchStrategy(isParallShortcut: Bool, isBrowser: Bool) -> LinkLaunchStrategy {
        guard isParallShortcut else {
            return .openLinks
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
