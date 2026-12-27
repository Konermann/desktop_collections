import AppKit

/// Fills the preview in the settings with the real code and the real apps, but in views of its own.
final class SwitcherPreviewRenderer {
    /// What the preview shows differently from the settings.
    enum Variant: Equatable {
        case option(SwitcherOption)
        case quickAccess(SwitcherEverywhereAppsDisplayMode)
    }

    private unowned let app: AppCoordinator
    private let views = SwitcherRenderer()
    let overlayView: SwitcherOverlayView
    /// The rows for each way to show Quick Access. No other option changes them.
    private var preparedContent: [SwitcherEverywhereAppsDisplayMode: SwitcherCoordinator.Content] = [:]

    init(app: AppCoordinator) {
        self.app = app
        overlayView = views.buildOverlay(around: NSView())
        overlayView.shrinksToFit = true
    }

    /// For changes of the apps, their windows or the collections.
    func forgetRows() {
        preparedContent.removeAll()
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
            let apps = row.items.count == 1 ? "1 app" : "\(row.items.count) apps"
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
        case .option(let option): option.set(true, in: &app.settings)
        case .quickAccess(let mode): app.settings.switcherEverywhereAppsDisplayMode = mode
        case nil: break
        }
        rendering.visibleFrameOverride = visibleFrame ?? screen?.visibleFrame
        prepareRows()
        if variant == .option(.searchesAllCollections), let search = searchExample {
            switcher.searchQuery = search
            switcher.inputSelectionController.refreshSelectedSwitcherItems()
        }
        return body()
    }

    private func prepareRows() {
        let switcher = app.switcherCoordinator
        let mode = switcher.optionsController.currentEverywhereAppsDisplayMode
        if let content = preparedContent[mode] {
            switcher.content = content
            return
        }
        switcher.searchQuery = ""
        switcher.selectedIndexByCollectionID = [:]
        switcher.shouldDeferMissingPlacementStatus = !switcher.prepareRows()
        preparedContent[mode] = switcher.content
    }

    /// The first letters of an app that only another collection has.
    private var searchExample: String? {
        let switcher = app.switcherCoordinator
        guard let current = switcher.renderingController.selectedSwitcherRow() else {
            return nil
        }
        let ownKeys = Set((current.items + switcher.everywhereItems).map(\.dedupeKey))
        let otherItems = switcher.rows
            .filter { !$0.isEverywhereRow && $0.configuration.id != current.configuration.id }
            .flatMap(\.items)
        return otherItems.lazy
            .filter { !ownKeys.contains($0.dedupeKey) }
            .map { $0.name.prefix(while: \.isLetter).prefix(3).lowercased() }
            .first { $0.count > 1 }
    }
}
