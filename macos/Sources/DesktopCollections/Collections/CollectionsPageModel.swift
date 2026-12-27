import SwiftUI

/// What the page "Collections" shows. The collection that is open there can be another one than the current one,
/// because looking at a collection never switches desktops.
final class CollectionsPageModel: ObservableObject {
    struct Card: Identifiable {
        let id: UUID
        let name: String
        let apps: [SettingsApp]
        /// Whether the displays show its desktops right now.
        let isVisible: Bool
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
        var cards: [Card] = []
        var displays: [Display] = []
        var apps: [SettingsApp] = []
        var appsWithoutPlace: [SettingsApp] = []
        /// Without a menu, the app does not get the links.
        var browsers: PopUpMenu?
        var editors: PopUpMenu?
    }

    private unowned let app: AppCoordinator
    /// Asks on a sheet and passes on the position of the chosen answer.
    lazy var ask: (CollectionQuestion, @escaping (Int) -> Void) -> Void = { [unowned self] question, answer in
        question.ask(on: app.window, answer: answer)
    }
    @Published private(set) var state = State()
    @Published private(set) var shownID: UUID?
    @Published var renamedID: UUID?
    @Published var openDisplayID: String?
    @Published var openAppID: String?

    init(app: AppCoordinator) {
        self.app = app
    }

    var appSettings: AppSettingsController {
        app.appSettingsController
    }

    var shownCard: Card? {
        state.cards.first { $0.id == shownID }
    }

    func refresh() {
        app.settingsService.ensureSelectedConfiguration()
        let collections = app.settings.configurations
        let visible = app.linkCollectionResolver.visibleCollection()
        if !collections.contains(where: { $0.id == shownID }) {
            shownID = visible?.id ?? collections.first?.id
        }
        var state = State()
        state.cards = collections.map { collection in
            Card(
                id: collection.id,
                name: collection.name,
                apps: appSettings.apps(in: .collection(collection.id)),
                isVisible: collection.id == visible?.id
            )
        }
        if let shown = collections.first(where: { $0.id == shownID }) {
            state.displays = app.displays.map { display(for: $0, in: shown) }
            state.apps = appSettings.apps(in: .collection(shown.id))
            state.appsWithoutPlace = shown.id == collections.first?.id ? appSettings.appsWithoutPlace() : []
            state.browsers = app.collectionLinkApps.browserMenu(for: shown)
            state.editors = app.collectionLinkApps.editorMenu(for: shown)
        }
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

    // MARK: Collections

    func show(_ id: UUID) {
        guard id != shownID else {
            return
        }
        shownID = id
        openAppID = nil
        refresh()
    }

    /// Somebody who opens the settings mostly wants to change what they see.
    func showVisibleCollection() {
        guard let visible = app.linkCollectionResolver.visibleCollection() else {
            return
        }
        renamedID = nil
        openDisplayID = nil
        show(visible.id)
    }

    /// The first time that a desktop would be added, the user decides about this and all later ones.
    func add() {
        guard app.settings.automaticallyManageSpacesForCollections == nil,
              app.collectionDesktopsController.isDesktopMissingForNextCollection else {
            addNow()
            return
        }
        ask(.addDesktop(displayCount: app.displays.count)) { [weak self] answer in
            self?.app.systemController.setManagesDesktops(answer == 0)
            self?.addNow()
        }
    }

    private func addNow() {
        let id = app.collectionActionsController.addCollection(like: shownIndex)
        show(id)
        renamedID = id
    }

    func rename(_ id: UUID, to name: String) {
        guard let index = index(of: id) else {
            return
        }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            app.setStatus("A collection needs a name.", isError: true)
            return
        }
        if (try? app.settingsService.renameConfiguration(at: index, to: name)) == true {
            didChange("Renamed the collection to \(name).")
        }
    }

    /// - Parameter offset: 1 for one place to the right, -1 for one to the left.
    func move(_ id: UUID, by offset: Int) {
        guard let index = index(of: id) else {
            return
        }
        // The service counts the position before the collection leaves its old one.
        move(from: index, to: offset > 0 ? index + offset + 1 : index + offset)
    }

    /// Puts a collection at the position of another one.
    func move(_ id: UUID, onto target: UUID) {
        guard id != target, let source = index(of: id), let destination = index(of: target) else {
            return
        }
        move(from: source, to: source < destination ? destination + 1 : destination)
    }

    private func move(from source: Int, to destination: Int) {
        if let moved = try? app.settingsService.moveConfiguration(from: source, to: destination) {
            didChange("Moved \(moved.name).")
        }
    }

    func canMove(_ id: UUID, by offset: Int) -> Bool {
        index(of: id).map { state.cards.indices.contains($0 + offset) } ?? false
    }

    /// Asks first if apps are in the collection, because nobody can bring it back, or if a desktop would go
    /// for the first time.
    func remove(_ id: UUID) {
        guard let card = state.cards.first(where: { $0.id == id }) else {
            return
        }
        let actions = app.collectionActionsController
        let desktopCount = app.collectionDesktopsController.ownDesktops(of: id).count
        if app.settings.automaticallyManageSpacesForCollections == nil, desktopCount > 0 {
            ask(.removeDesktops(of: card.name, count: desktopCount)) { [weak self] answer in
                guard answer < 2 else {
                    return
                }
                self?.app.systemController.setManagesDesktops(answer == 0)
                actions.removeCollection(id, withDesktops: answer == 0)
            }
            return
        }
        let removesDesktops = app.settings.automaticallyManageSpacesForCollections == true
        guard !card.apps.isEmpty else {
            actions.removeCollection(id, withDesktops: removesDesktops)
            return
        }
        ask(.remove(card.name, desktopCount: removesDesktops ? desktopCount : 0)) { answer in
            if answer == 0 {
                actions.removeCollection(id, withDesktops: removesDesktops)
            }
        }
    }

    private func index(of id: UUID?) -> Int? {
        app.settings.configurations.firstIndex { $0.id == id }
    }

    private var shownIndex: Int? {
        index(of: shownID)
    }

    // MARK: Desktops

    func switchToShownCollection() {
        if let shownIndex {
            app.collectionActionsController.selectCollection(at: shownIndex)
        }
    }

    func setDesktop(_ number: Int, displayID: String) {
        guard let shownIndex, let name = shownCard?.name else {
            return
        }
        try? app.settingsService.updateDesktopAssignment(
            configurationIndex: shownIndex,
            displayID: displayID,
            desktopNumber: number
        )
        didChange("\(name) uses desktop \(number) there.")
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

    func refreshDisplays() {
        app.collectionActionsController.refreshDisplays()
    }

    func resetDesktopNumbers() {
        app.collectionActionsController.resetCollectionDesktopNumbers()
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

    // MARK: Links

    func setBrowser(_ id: String) {
        if let shownIndex {
            app.collectionLinkApps.setBrowser(id, collectionIndex: shownIndex)
        }
    }

    func setEditor(_ id: String) {
        if let shownIndex {
            app.collectionLinkApps.setEditor(id, collectionIndex: shownIndex)
        }
    }

    func showLinksPage() {
        app.settingsWindowModel.selectTab(.links)
    }

    private func didChange(_ message: String) {
        app.saveSettings()
        app.invalidateSwitcherPlacementStatusCache()
        refresh()
        app.logChange(message)
    }
}
