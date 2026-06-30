import AppKit
import Foundation

final class SwitcherSessionState {
    let renderer = SwitcherRenderer()
    let inputController = SwitcherInputController()
    let appIdentityService = SwitcherAppIdentityService()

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
}
