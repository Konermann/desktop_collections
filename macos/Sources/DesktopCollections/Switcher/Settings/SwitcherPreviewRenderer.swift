import AppKit

/// Fills the preview in the settings with the real code and the real apps, but in views of its own.
final class SwitcherPreviewRenderer {
    /// What the preview shows differently from the settings.
    enum Variant: Equatable {
        case option(SwitcherOption, isOn: Bool)
        case quickAccess(SwitcherEverywhereAppsDisplayMode)
    }

    /// The rows depend on nothing else in the settings.
    private struct RowsKey: Hashable {
        let quickAccessMode: SwitcherEverywhereAppsDisplayMode
        let collectionID: UUID?
    }

    private unowned let app: AppCoordinator
    private var views = SwitcherRenderer()
    private(set) lazy var overlayView = makeOverlay()
    private var preparedContent: [RowsKey: SwitcherCoordinator.Content] = [:]
    /// The bubble whose apps the preview shows. Without one, it is as the switcher would open now.
    var focus: BubbleID?

    init(app: AppCoordinator) {
        self.app = app
    }

    private func makeOverlay() -> SwitcherOverlayView {
        let overlayView = views.buildOverlay(around: NSView())
        overlayView.isPreview = true
        return overlayView
    }

    /// For changes of the apps, their windows or the collections.
    func forgetRows() {
        preparedContent.removeAll()
    }

    /// While nobody sees the settings.
    func releaseViews() {
        forgetRows()
        views = SwitcherRenderer()
        overlayView = makeOverlay()
    }

    func show(_ variant: Variant?, on screen: NSScreen?) {
        withPreparedSwitcher(showing: variant, on: screen) {
            app.switcherCoordinator.renderingController.renderSwitcherItems(into: views)
        }
    }

    /// Measures the switcher like a real opening, so the sizes are the real ones.
    func iconSizes(on screen: NSScreen?) -> SwitcherIconSizePreview {
        withPreparedSwitcher(showing: nil, on: screen) {
            let switcher = app.switcherCoordinator
            let options = switcher.optionsController
            return SwitcherIconSizePreview(
                appearance: switcher.renderingController.switcherLayoutMetrics(for: screen).currentAppearance,
                usageRange: options.isAdaptiveSizingEnabled ? options.usageIconSizeRange : nil,
                place: options.shouldFitIconSizesToAvailableSpace ? currentPlace : nil
            )
        }
    }

    private var currentPlace: String? {
        app.switcherCoordinator.renderingController.selectedSwitcherRow().map { row in
            let count = app.switcherCoordinator.items.count
            let apps = count == 1 ? "1 app" : "\(count) apps"
            return "\(row.configuration.name) with \(apps) on this display"
        }
    }

    /// Lends the rows and the settings of the switcher, and brings back everything afterwards.
    private func withPreparedSwitcher<Result>(
        showing variant: Variant?,
        on screen: NSScreen?,
        _ body: () -> Result
    ) -> Result {
        let switcher = app.switcherCoordinator
        let rendering = switcher.renderingController
        let settings = app.settings
        let content = switcher.content
        let visibleFrame = rendering.visibleFrameOverride
        defer {
            app.settings = settings
            switcher.content = content
            rendering.visibleFrameOverride = visibleFrame
        }

        switch variant {
        case .option(let option, let isOn): option.set(isOn, in: &app.settings)
        case .quickAccess(let mode): app.settings.switcherEverywhereAppsDisplayMode = mode
        case nil: break
        }
        rendering.visibleFrameOverride = visibleFrame ?? screen?.visibleFrame
        if let collectionID = focus?.collectionID {
            app.settings.selectedConfigurationID = collectionID
        }
        prepareRows()
        if case .option(.searchesAllCollections, _) = variant {
            searchHereAndElsewhere()
        } else if variant == nil {
            showFocus()
        }
        return body()
    }

    /// Goes to Quick Access or to the apps without a place, or types the name of an app that only the search finds.
    private func showFocus() {
        let switcher = app.switcherCoordinator
        let isQuickAccessShown = switcher.optionsController.currentEverywhereAppsDisplayMode != .hidden
        switch focus {
        case .quickAccess where isQuickAccessShown:
            let previous = switcher.selectedCollectionIndex
            select(.quickAccess)
            switcher.returnCollectionIndexBeforeEverywhere = previous
        case .quickAccess:
            search(for: switcher.everywhereItems)
        case .searchOnly:
            search(for: switcher.searchOnlyItems)
        case .unsorted:
            select(.unsorted)
        default:
            break
        }
    }

    private func select(_ kind: SwitcherCollectionRow.Kind) {
        let switcher = app.switcherCoordinator
        guard let row = switcher.rows.firstIndex(where: { $0.kind == kind }) else {
            return
        }
        switcher.selectedCollectionIndex = row
        switcher.inputSelectionController.refreshSelectedSwitcherItems()
    }

    private func prepareRows() {
        let switcher = app.switcherCoordinator
        let key = RowsKey(
            quickAccessMode: switcher.optionsController.currentEverywhereAppsDisplayMode,
            collectionID: app.settings.selectedConfigurationID
        )
        if let content = preparedContent[key] {
            switcher.content = content
            return
        }
        switcher.searchQuery = ""
        switcher.selectedIndexByCollectionID = [:]
        switcher.shouldDeferMissingPlacementStatus = !switcher.prepareRows()
        preparedContent[key] = switcher.content
    }

    /// Types the first letters of one of these apps.
    private func search(for items: [SwitcherItem]) {
        if let letters = items.lazy.map({ Self.letters(3, of: $0) }).first(where: { $0.count > 1 }) {
            search(for: letters)
        }
    }

    private func search(for letters: String) {
        let switcher = app.switcherCoordinator
        switcher.searchQuery = letters
        switcher.inputSelectionController.refreshSelectedSwitcherItems()
    }

    private static func letters(_ count: Int, of item: SwitcherItem) -> String {
        item.name.prefix(while: \.isLetter).prefix(count).lowercased()
    }

    /// Letters that find an app here and one in another collection show best what a wider search is good for.
    private func searchHereAndElsewhere() {
        let switcher = app.switcherCoordinator
        guard let current = switcher.renderingController.selectedSwitcherRow() else {
            return
        }
        let own = switcher.items + switcher.everywhereItems
        let ownKeys = Set(own.map(\.dedupeKey)), ownLetters = Set(own.map { Self.letters(2, of: $0) })
        let others = switcher.rows
            .filter { $0.isCollection && $0.configuration.id != current.configuration.id }
            .flatMap(\.items)
            .filter { !ownKeys.contains($0.dedupeKey) }
        if let shared = others.lazy.map({ Self.letters(2, of: $0) }).first(where: { $0.count == 2 && ownLetters.contains($0) }) {
            search(for: shared)
        } else {
            search(for: others)
        }
    }
}
