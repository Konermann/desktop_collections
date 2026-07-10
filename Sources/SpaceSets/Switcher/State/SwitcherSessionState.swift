import AppKit
import Foundation

final class SwitcherSessionState {
    let renderer = SwitcherRenderer()
    let inputController = SwitcherInputController()
    let appIdentityService = SwitcherAppIdentityService()
    var modifierStateMachine = SwitcherModifierStateMachine()

    var rows: [SwitcherCollectionRow] = []
    var everywhereItems: [SwitcherItem] = []
    var items: [SwitcherItem] = []
    var selectedCollectionIndex = 0
    var selectedIndex = 0
    var returnCollectionIndexBeforeEverywhere: Int?
    var lastMouseMovementTime: TimeInterval = 0
    var suppressShortcutKeyUntil: TimeInterval = 0
    var previousApplication: NSRunningApplication?
    var previewedApplication: NSRunningApplication?
    var appOrderSnapshot: [NSRunningApplication] = []
    var didPreviewApplication = false
    var selectedIndexByCollectionID: [UUID: Int] = [:]
    var searchQuery = ""
    var shouldDeferMissingPlacementStatus = false
    var isPreviewActivation = false
    var appUsageOrder: [String: TimeInterval] = [:]
    var highlightedAssignmentAppIDs: Set<String> = []
    var lastDuplicateLogSignature: String?
    var lastDuplicateLogTime: TimeInterval = 0
}
