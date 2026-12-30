import AppKit

/// Draws in advance what the switcher will probably show next: the rows with which it opens, and, while it is open,
/// everything that is one key away.
///
/// After a pause, the processor needs some milliseconds until it is fast again. So a key press should only show what is
/// there already. Checking whether that is still right comes afterwards.
final class SwitcherPreparation {
    private struct Opening {
        var content: SwitcherCoordinator.Content
        var visibleFrame: NSRect
    }

    /// Changes often come together, for example when an app starts.
    private static let pause = 0.15
    /// People often use the switcher several times in a row.
    private static let timeUntilRest = 10.0

    private unowned let app: AppCoordinator
    private var opening: Opening?
    private var pendingOpening: DispatchWorkItem?
    private var pendingRest: DispatchWorkItem?
    /// The rows that are one key away, but not drawn yet.
    private var pendingNeighbors: [Int] = []
    private var areNeighborsScheduled = false

    init(app: AppCoordinator) {
        self.app = app
    }

    private var switcher: SwitcherCoordinator {
        app.switcherCoordinator
    }

    private var isOpen: Bool {
        switcher.renderer.panel?.isVisible == true
    }

    // MARK: - While the switcher is closed

    /// For everything that changes how the switcher looks when it opens.
    func contentDidChange() {
        opening = nil
        pendingOpening?.cancel()
        guard switcher.isRuntimePrepared, !isOpen else {
            return
        }
        let work = DispatchWorkItem { [weak self] in
            self?.drawOpening()
        }
        pendingOpening = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pause, execute: work)
    }

    var isOpeningDrawn: Bool {
        opening != nil
    }

    /// Fills the hidden panel. What has been selected last stays selected for everybody else.
    func drawOpening() {
        pendingOpening?.cancel()
        guard switcher.renderer.panel?.isVisible == false else {
            return
        }
        let content = switcher.content
        defer { switcher.content = content }
        switcher.searchQuery = ""
        switcher.selectedIndexByCollectionID = [:]
        switcher.shouldDeferMissingPlacementStatus = !switcher.prepareRows()
        defer { switcher.shouldDeferMissingPlacementStatus = false }
        opening = nil
        guard switcher.hasItems else {
            return
        }
        switcher.renderingController.renderSwitcherItems()
        if let screen = switcher.renderingController.switcherScreen() {
            switcher.renderingController.fitPanel(to: screen)
        }
        switcher.renderer.display()
        opening = Opening(content: switcher.content, visibleFrame: switcher.renderingController.visibleFrame)
        restLater()
    }

    private func restLater() {
        pendingRest?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.rest()
        }
        pendingRest = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.timeUntilRest, execute: work)
    }

    /// Only keeps in memory what the switcher opens with. The settings show the same pictures while they are open.
    func rest() {
        pendingRest?.cancel()
        guard !isOpen, app.window == nil else {
            return
        }
        switcher.renderer.releaseHiddenViews()
        let shown = switcher.renderer.scene?.pictures ?? []
        SwitcherIconPictures.shared.rest(except: shown)
        SwitcherTextPictures.shared.rest(except: shown)
    }

    /// Selects what the hidden panel shows. Returns false if something has changed since then.
    func useOpening() -> Bool {
        pendingOpening?.cancel()
        guard let opening, opening.visibleFrame == switcher.renderingController.visibleFrame else {
            return false
        }
        self.opening = nil
        switcher.content = opening.content
        return true
    }

    // MARK: - While the switcher is open

    /// Shows the selected row at once. Returns false if it is not drawn yet.
    @discardableResult
    func showNeighbor() -> Bool {
        let renderer = switcher.renderer
        guard !switcher.searchController.isActive,
              let scene = renderer.readyScene(for: switcher.renderingController.selectedSwitcherRow()?.configuration.id),
              switcher.renderingController.highlightSelectedItem(in: scene) else {
            return false
        }
        renderer.show(scene)
        renderer.fitOverlay()
        renderer.display()
        return true
    }

    /// One after another, so that no key press has to wait for all of them.
    func drawNeighbors() {
        guard isOpen, !switcher.searchController.isActive,
              switcher.placementSnapshotController.cachedSnapshot != nil else {
            pendingNeighbors = []
            return
        }
        pendingNeighbors = switcher.inputSelectionController.rowsWithinOneKey
            .filter { $0 != switcher.selectedCollectionIndex }
        scheduleNeighbor()
    }

    private func scheduleNeighbor() {
        guard !pendingNeighbors.isEmpty, !areNeighborsScheduled else {
            return
        }
        areNeighborsScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }
            areNeighborsScheduled = false
            if isOpen, !pendingNeighbors.isEmpty {
                drawNeighbor(pendingNeighbors.removeFirst())
                scheduleNeighbor()
            }
        }
    }

    /// Draws a row as if it was selected.
    func drawNeighbor(_ index: Int) {
        let content = switcher.content, settings = app.settings
        defer {
            switcher.content = content
            app.settings = settings
        }
        let selection = switcher.inputSelectionController
        let neighbors = Set(selection.rowsWithinOneKey.map { switcher.rows[$0].configuration.id })
        selection.select(rowAt: index)
        let row = switcher.rows[index]
        if row.isCollection, switcher.optionsController.shouldApplyCollectionWhileBrowsing {
            app.settings.selectedConfigurationID = row.configuration.id
        }
        guard let scene = switcher.renderer.scene(for: row.configuration.id, keeping: neighbors),
              scene !== switcher.renderer.scene else {
            return
        }
        switcher.renderingController.draw(in: scene)
        scene.isReady = true
    }
}
