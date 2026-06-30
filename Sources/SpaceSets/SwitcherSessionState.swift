import AppKit
import Foundation

final class SwitcherRenderer {
    var panel: SwitcherPanel?
    var stack: NSStackView?
    var titleOverlayView: NSView?
    var containerWidthConstraint: NSLayoutConstraint?
    var containerHeightConstraint: NSLayoutConstraint?
}

final class SwitcherInputController {
    var keyMonitor: Any?
    var flagsMonitor: Any?
    var mouseMonitor: Any?
    var globalMouseDownMonitor: Any?
    var resignActiveObserver: NSObjectProtocol?

    func removeMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let flagsMonitor {
            NSEvent.removeMonitor(flagsMonitor)
            self.flagsMonitor = nil
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        if let globalMouseDownMonitor {
            NSEvent.removeMonitor(globalMouseDownMonitor)
            self.globalMouseDownMonitor = nil
        }
        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
            self.resignActiveObserver = nil
        }
    }
}

final class SwitcherSessionState {
    let renderer = SwitcherRenderer()
    let inputController = SwitcherInputController()

    var rows: [SwitcherCollectionRow] = []
    var items: [SwitcherItem] = []
    var selectedCollectionIndex = 0
    var selectedIndex = 0
    var returnCollectionIndexBeforeEverywhere: Int?
    var wasCommandModifierDown = false
    var wasOptionModifierDown = false
    var lastMouseMovementTime: TimeInterval = 0
    var suppressShortcutKeyUntil: TimeInterval = 0
    var previousApplication: NSRunningApplication?
    var previewedApplication: NSRunningApplication?
    var appOrderSnapshot: [NSRunningApplication] = []
    var selectedIndexByCollectionID: [UUID: Int] = [:]
    var placementStatusCache: [String: SwitcherAppPlacementStatus] = [:]
    var placementStatusCacheGeneration = 0
    var shouldDeferMissingPlacementStatus = false
    var isPreviewActivation = false
    var appUsageOrder: [String: TimeInterval] = [:]
    var highlightedAssignmentAppIDs: Set<String> = []
    var lastDuplicateLogSignature: String?
    var lastDuplicateLogTime: TimeInterval = 0
    var displayNameByPID: [pid_t: String] = [:]
    var iconPathByPID: [pid_t: String] = [:]
    var processCommandLineCache: [pid_t: String] = [:]
    var processEnvironmentLineCache: [pid_t: String] = [:]
    var parallShortcutAppsCache: [ParallShortcutApp]?
}
