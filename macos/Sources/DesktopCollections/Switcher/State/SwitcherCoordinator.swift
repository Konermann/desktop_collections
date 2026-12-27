import AppKit
import Foundation

final class SwitcherCoordinator {
    private unowned let app: AppCoordinator
    private var isRuntimePrepared = false
    private var isDrawnInAdvance = false

    let renderer = SwitcherRenderer()
    let inputController = SwitcherInputController()
    let appIdentityService = SwitcherAppIdentityService()
    let activationService = SwitcherActivationService()
    let placementService = SwitcherPlacementService()
    var modifierStateMachine = SwitcherModifierStateMachine()
    var scrollAccumulator = SwitcherScrollAccumulator()

    var rows: [SwitcherCollectionRow] = []
    var everywhereItems: [SwitcherItem] = []
    var searchOnlyItems: [SwitcherItem] = []
    /// Running apps without a place.
    var unsortedItems: [SwitcherItem] = []
    /// Everything that the user can choose in the selected row.
    var items: [SwitcherItem] = []
    var selectedCollectionIndex = 0
    var selectedIndex = 0
    var returnCollectionIndexBeforeEverywhere: Int?
    var lastMouseMovementTime: TimeInterval = 0
    var lastMouseLocation: NSPoint?
    var suppressShortcutKeyUntil: TimeInterval = 0
    var previousApplication: NSRunningApplication?
    var originConfigurationID: UUID?
    var didApplyCollectionWhileBrowsing = false
    var selectedIndexByCollectionID: [UUID: Int] = [:]
    var searchQuery = ""
    var shouldDeferMissingPlacementStatus = false
    var appUsageOrder: [String: TimeInterval] = [:]
    var lastDuplicateLogSignature: String?
    var lastDuplicateLogTime: TimeInterval = 0

    lazy var appIdentityCacheController = SwitcherAppIdentityCacheController(app: app)
    lazy var activationController = SwitcherActivationController(app: app)
    lazy var applicationStarter = ApplicationStarter(app: app)
    lazy var transitionController = SwitcherTransitionController(app: app)
    lazy var discoveryController = SwitcherDiscoveryController(app: app)
    lazy var inputSelectionController = SwitcherInputSelectionController(app: app)
    lazy var searchController = SwitcherSearchController(app: app)
    lazy var renderingController = SwitcherRenderingController(app: app)
    lazy var placementController = SwitcherPlacementController(app: app)
    lazy var placementSnapshotController = SwitcherPlacementSnapshotController(app: app)
    lazy var unexpectedAppsController = SwitcherUnexpectedAppsController(app: app)
    lazy var appIdentityLookupController = SwitcherAppIdentityLookupController(app: app)
    lazy var discoveryDiagnosticsController = SwitcherDiscoveryDiagnosticsController(app: app)
    lazy var optionsController = SwitcherOptionsController(app: app)
    lazy var usageController = SwitcherUsageController(app: app)
    lazy var settingsAppSnapshotController = SwitcherSettingsAppSnapshotController(app: app)

    init(app: AppCoordinator) {
        self.app = app
    }

    func prepareForRuntime() {
        guard !isRuntimePrepared else {
            return
        }

        _ = optionsController.currentEverywhereAppsDisplayMode
        _ = usageController
        renderingController.buildSwitcherPanelIfNeeded()
        discoveryController.prewarmSwitcherIcons()
        isRuntimePrepared = true
        desktopCollectionsDebugLog("switcher runtime prepared", category: "Lifecycle")
    }

    /// The first drawing has to make all views, so it happens once before somebody waits for it.
    func drawInAdvance() {
        guard !isDrawnInAdvance, renderer.panel?.isVisible == false else {
            return
        }
        isDrawnInAdvance = true
        let content = content
        defer { self.content = content }
        prepareRows()
        renderingController.renderSwitcherItems()
    }

    /// Fill the rows and select the current collection, as the switcher shows them when it opens.
    /// Returns whether the places of the windows are known already.
    @discardableResult
    func prepareRows() -> Bool {
        let model = DesktopCollectionsProfiler.measure("Switcher.collectionModel", thresholdMs: 5) {
            discoveryController.availableSwitcherCollectionModel()
        }
        replaceCollectionModel(model)
        let appliedCachedSnapshot = placementSnapshotController
            .applyCachedSnapshotIfAvailable(refreshSelection: false)
        selectedCollectionIndex = renderingController.selectedConfigurationSwitcherRowIndex()
        selectedIndex = 0
        returnCollectionIndexBeforeEverywhere = nil
        inputSelectionController.refreshSelectedSwitcherItems()
        return appliedCachedSnapshot
    }

    func replaceCollectionModel(_ model: SwitcherCollectionModel) {
        rows = model.rows
        everywhereItems = model.everywhereItems
        searchOnlyItems = model.searchOnlyItems
        unsortedItems = model.unsortedItems
    }

    /// Apps without a place are beside every collection. Quick Access has no space for them.
    func unsortedItems(in row: SwitcherCollectionRow) -> [SwitcherItem] {
        row.isEverywhereRow ? [] : unsortedItems
    }

    var hasItems: Bool {
        rows.contains { !$0.items.isEmpty } ||
            ![everywhereItems, searchOnlyItems, unsortedItems].allSatisfy(\.isEmpty)
    }

    /// Everything that decides what the switcher shows, apart from the settings.
    struct Content {
        var rows: [SwitcherCollectionRow]
        var everywhereItems: [SwitcherItem]
        var searchOnlyItems: [SwitcherItem]
        var unsortedItems: [SwitcherItem]
        var items: [SwitcherItem]
        var selectedCollectionIndex: Int
        var selectedIndex: Int
        var returnCollectionIndexBeforeEverywhere: Int?
        var selectedIndexByCollectionID: [UUID: Int]
        var searchQuery: String
        var shouldDeferMissingPlacementStatus: Bool
    }

    var content: Content {
        get {
            Content(
                rows: rows,
                everywhereItems: everywhereItems,
                searchOnlyItems: searchOnlyItems,
                unsortedItems: unsortedItems,
                items: items,
                selectedCollectionIndex: selectedCollectionIndex,
                selectedIndex: selectedIndex,
                returnCollectionIndexBeforeEverywhere: returnCollectionIndexBeforeEverywhere,
                selectedIndexByCollectionID: selectedIndexByCollectionID,
                searchQuery: searchQuery,
                shouldDeferMissingPlacementStatus: shouldDeferMissingPlacementStatus
            )
        }
        set {
            rows = newValue.rows
            everywhereItems = newValue.everywhereItems
            searchOnlyItems = newValue.searchOnlyItems
            unsortedItems = newValue.unsortedItems
            items = newValue.items
            selectedCollectionIndex = newValue.selectedCollectionIndex
            selectedIndex = newValue.selectedIndex
            returnCollectionIndexBeforeEverywhere = newValue.returnCollectionIndexBeforeEverywhere
            selectedIndexByCollectionID = newValue.selectedIndexByCollectionID
            searchQuery = newValue.searchQuery
            shouldDeferMissingPlacementStatus = newValue.shouldDeferMissingPlacementStatus
        }
    }
}
