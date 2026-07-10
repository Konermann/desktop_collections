import AppKit
import Foundation

final class SwitcherCoordinator {
    private unowned let app: AppCoordinator
    private var isRuntimePrepared = false
    let session = SwitcherSessionState()
    let activationService = SwitcherActivationService()
    let placementService = SwitcherPlacementService()

    lazy var appIdentityCacheController = SwitcherAppIdentityCacheController(app: app)
    lazy var stateController = SwitcherStateController(app: app)
    lazy var activationController = SwitcherActivationController(app: app)
    lazy var discoveryController = SwitcherDiscoveryController(app: app)
    lazy var inputSelectionController = SwitcherInputSelectionController(app: app)
    lazy var searchController = SwitcherSearchController(app: app)
    lazy var renderingController = SwitcherRenderingController(app: app)
    lazy var placementController = SwitcherPlacementController(app: app)
    lazy var unexpectedAppsController = SwitcherUnexpectedAppsController(app: app)
    lazy var appIdentityLookupController = SwitcherAppIdentityLookupController(app: app)
    lazy var discoveryDiagnosticsController = SwitcherDiscoveryDiagnosticsController(app: app)
    lazy var optionsController = SwitcherOptionsController(app: app)
    lazy var blocklistController = SwitcherBlocklistController(app: app)
    lazy var assignmentRowsController = SwitcherAssignmentRowsController(app: app)
    lazy var assignmentControlsController = SwitcherAssignmentControlsController(app: app)
    lazy var assignmentActionsController = SwitcherAssignmentActionsController(app: app)

    init(app: AppCoordinator) {
        self.app = app
    }

    func prepareForRuntime() {
        guard !isRuntimePrepared else {
            return
        }

        _ = optionsController.currentEverywhereAppsDisplayMode
        renderingController.buildSwitcherPanelIfNeeded()
        isRuntimePrepared = true
        spacesetsDebugLog("switcher runtime prepared", category: "Lifecycle")
    }

    func replaceCollectionModel(_ model: SwitcherCollectionModel) {
        rows = model.rows
        session.everywhereItems = model.everywhereItems
    }

    var panel: SwitcherPanel? {
        get { session.renderer.panel }
        set { session.renderer.panel = newValue }
    }

    var stack: NSStackView? {
        get { session.renderer.stack }
        set { session.renderer.stack = newValue }
    }

    var titleOverlayView: NSView? {
        get { session.renderer.titleOverlayView }
        set { session.renderer.titleOverlayView = newValue }
    }

    var containerWidthConstraint: NSLayoutConstraint? {
        get { session.renderer.containerWidthConstraint }
        set { session.renderer.containerWidthConstraint = newValue }
    }

    var containerHeightConstraint: NSLayoutConstraint? {
        get { session.renderer.containerHeightConstraint }
        set { session.renderer.containerHeightConstraint = newValue }
    }

    var rows: [SwitcherCollectionRow] {
        get { session.rows }
        set { session.rows = newValue }
    }

    var items: [SwitcherItem] {
        get { session.items }
        set { session.items = newValue }
    }

    var selectedCollectionIndex: Int {
        get { session.selectedCollectionIndex }
        set { session.selectedCollectionIndex = newValue }
    }

    var selectedIndex: Int {
        get { session.selectedIndex }
        set { session.selectedIndex = newValue }
    }

    var returnCollectionIndexBeforeEverywhere: Int? {
        get { session.returnCollectionIndexBeforeEverywhere }
        set { session.returnCollectionIndexBeforeEverywhere = newValue }
    }

    var lastMouseMovementTime: TimeInterval {
        get { session.lastMouseMovementTime }
        set { session.lastMouseMovementTime = newValue }
    }

    var suppressShortcutKeyUntil: TimeInterval {
        get { session.suppressShortcutKeyUntil }
        set { session.suppressShortcutKeyUntil = newValue }
    }

    var previousApplication: NSRunningApplication? {
        get { session.previousApplication }
        set { session.previousApplication = newValue }
    }

    var previewedApplication: NSRunningApplication? {
        get { session.previewedApplication }
        set { session.previewedApplication = newValue }
    }

    var appOrderSnapshot: [NSRunningApplication] {
        get { session.appOrderSnapshot }
        set { session.appOrderSnapshot = newValue }
    }

    var didPreviewApplication: Bool {
        get { session.didPreviewApplication }
        set { session.didPreviewApplication = newValue }
    }

    var selectedIndexByCollectionID: [UUID: Int] {
        get { session.selectedIndexByCollectionID }
        set { session.selectedIndexByCollectionID = newValue }
    }

    var shouldDeferMissingPlacementStatus: Bool {
        get { session.shouldDeferMissingPlacementStatus }
        set { session.shouldDeferMissingPlacementStatus = newValue }
    }

    var isPreviewActivation: Bool {
        get { session.isPreviewActivation }
        set { session.isPreviewActivation = newValue }
    }

    var appUsageOrder: [String: TimeInterval] {
        get { session.appUsageOrder }
        set { session.appUsageOrder = newValue }
    }

    var highlightedAssignmentAppIDs: Set<String> {
        get { session.highlightedAssignmentAppIDs }
        set { session.highlightedAssignmentAppIDs = newValue }
    }

    var lastDuplicateLogSignature: String? {
        get { session.lastDuplicateLogSignature }
        set { session.lastDuplicateLogSignature = newValue }
    }

    var lastDuplicateLogTime: TimeInterval {
        get { session.lastDuplicateLogTime }
        set { session.lastDuplicateLogTime = newValue }
    }

    var displayNameByPID: [pid_t: String] {
        get { session.appIdentityService.displayNameByPID }
        set { session.appIdentityService.displayNameByPID = newValue }
    }

    var iconPathByPID: [pid_t: String] {
        get { session.appIdentityService.iconPathByPID }
        set { session.appIdentityService.iconPathByPID = newValue }
    }

    var processCommandLineCache: [pid_t: String] {
        get { session.appIdentityService.processCommandLineCache }
        set { session.appIdentityService.processCommandLineCache = newValue }
    }

    var processEnvironmentLineCache: [pid_t: String] {
        get { session.appIdentityService.processEnvironmentLineCache }
        set { session.appIdentityService.processEnvironmentLineCache = newValue }
    }

    var parallShortcutAppsCache: [ParallShortcutApp]? {
        get { session.appIdentityService.parallShortcutAppsCache }
        set { session.appIdentityService.parallShortcutAppsCache = newValue }
    }
}
