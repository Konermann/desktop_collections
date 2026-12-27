import SwiftUI

/// What the page "Desktops" shows: the desktops of one collection on every display.
final class DesktopsPageModel: ObservableObject {
    struct Collection: Identifiable {
        let id: UUID
        let name: String
        let color: BubbleColor
    }

    struct Display: Identifiable {
        let id: String
        let systemName: String
        let customName: String
        let frame: NSRect
        let isBuiltIn: Bool
        let desktop: Int
        let desktopName: String
        /// The desktops that macOS has on this display, if that is known.
        let existingDesktops: [Int]

        var name: String {
            customName.isEmpty ? systemName : customName
        }

        /// A desktop that somebody has removed in Mission Control.
        var isDesktopMissing: Bool {
            !existingDesktops.isEmpty && !existingDesktops.contains(desktop)
        }
    }

    struct State {
        var collections: [Collection] = []
        var displays: [Display] = []
        /// What has to happen so that every collection has a desktop of its own. Nothing if that is so already.
        var match: CollectionDesktopsController.Match?
    }

    private unowned let app: AppCoordinator
    /// Asks on a sheet and passes on the position of the chosen answer.
    lazy var ask: (CollectionQuestion, @escaping (Int) -> Void) -> Void = { [unowned self] question, answer in
        question.ask(on: app.window, answer: answer)
    }
    @Published private(set) var state = State()
    /// Can be another collection than the current one, because looking at it never switches desktops.
    @Published private(set) var shownID: UUID?
    @Published var openDisplayID: String?

    init(app: AppCoordinator) {
        self.app = app
    }

    var shownName: String {
        shown?.name ?? ""
    }

    var shown: Collection? {
        state.collections.first { $0.id == shownID }
    }

    func refresh() {
        app.settingsService.ensureSelectedConfiguration()
        let visible = app.linkCollectionResolver.visibleCollection()
        let collections = app.settings.configurations
        if !collections.contains(where: { $0.id == shownID }) {
            shownID = visible?.id ?? collections.first?.id
        }
        var state = State()
        state.collections = collections.map {
            Collection(id: $0.id, name: $0.name, color: BubbleColor(of: $0))
        }
        if let shown = collections.first(where: { $0.id == shownID }) {
            state.displays = app.displays.map { display(for: $0, in: shown) }
        }
        state.match = app.collectionDesktopsController.missingMatch
        self.state = state
    }

    private func display(for display: DisplayInfo, in collection: DesktopConfiguration) -> Display {
        let desktop = collection.assignments[display.id] ?? 1
        return Display(
            id: display.id,
            systemName: display.name,
            customName: app.workspaceNaming.customMonitorName(for: display.id) ?? "",
            frame: display.frame,
            isBuiltIn: display.isBuiltIn,
            desktop: desktop,
            desktopName: app.workspaceNaming.customDesktopName(for: desktop) ?? "",
            existingDesktops: (app.desktopSpaceIDByDisplayID[display.id] ?? [:]).keys.sorted()
        )
    }

    func show(_ id: UUID) {
        guard id != shownID else {
            return
        }
        shownID = id
        refresh()
    }

    func switchToShownCollection() {
        if let shownIndex {
            app.collectionActionsController.selectCollection(at: shownIndex)
        }
    }

    private var shownIndex: Int? {
        app.settings.configurations.firstIndex { $0.id == shownID }
    }

    // MARK: Changing

    func setDesktop(_ number: Int, displayID: String) {
        guard let shownIndex else {
            return
        }
        try? app.settingsService.updateDesktopAssignment(
            configurationIndex: shownIndex,
            displayID: displayID,
            desktopNumber: number
        )
        didChange("\(shownName) uses desktop \(number) there.")
    }

    /// Everywhere this desktop is used, the name is the same.
    func setDesktopName(_ name: String, desktop: Int) {
        app.settingsService.setDesktopName(name, desktopNumber: desktop)
        didChange("Saved the name of desktop \(desktop).")
    }

    func setDisplayName(_ name: String, displayID: String) {
        app.settingsService.setMonitorName(name, displayID: displayID)
        didChange("Saved the name of the display.")
    }

    /// Which other collections use a desktop.
    func collections(using desktop: Int, displayID: String) -> [String] {
        app.settings.configurations
            .filter { $0.id != shownID && $0.assignments[displayID] == desktop }
            .map(\.name)
    }

    /// Asks first if desktops would go.
    func matchDesktops() {
        app.collectionsController.commitEditing()
        app.collectionsController.reloadDisplays()
        let desktops = app.collectionDesktopsController
        let count = desktops.leftOverDesktopCount
        guard count > 0 else {
            desktops.match()
            return
        }
        ask(.removeLeftOverDesktops(count)) { answer in
            if answer == 0 {
                desktops.match()
            }
        }
    }

    private func didChange(_ message: String) {
        app.saveSettings()
        app.invalidateSwitcherPlacementStatusCache()
        refresh()
        app.logChange(message)
    }
}
