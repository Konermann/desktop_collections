import SwiftUI

/// What the page "Collections" shows: a bubble for every place where apps can be.
final class CollectionsPageModel: ObservableObject {
    private unowned let app: AppCoordinator
    /// Asks on a sheet and passes on the position of the chosen answer.
    lazy var ask: (Question, @escaping (Int) -> Void) -> Void = { [unowned self] question, answer in
        question.ask(on: app.window, answer: answer)
    }
    @Published private(set) var content = BubbleContent()
    /// Empty if the app arranges the bubbles.
    @Published private(set) var places = ChosenPlaces()
    /// The bubble that the switcher above shows. Choosing one never switches desktops.
    @Published private(set) var selectedID: BubbleID?
    @Published private(set) var showsHidden = false
    @Published private(set) var hiddenCount = 0
    @Published var renamedID: UUID?
    /// The app whose options are open.
    @Published var openAppID: String?
    /// The bubble whose list of all apps is open.
    @Published var addingID: BubbleID?

    init(app: AppCoordinator) {
        self.app = app
    }

    var appSettings: AppSettingsController {
        app.appSettingsController
    }

    var openApp: SettingsApp? {
        openAppID.flatMap { content.app($0)?.app }
    }

    func refresh() {
        app.settingsService.ensureSelectedConfiguration()
        let visible = app.linkCollectionResolver.visibleCollection()
        let content = makeContent(visibleID: visible?.id)
        if content != self.content {
            self.content = content
        }
        let places = savedPlaces(of: content)
        if places != self.places {
            self.places = places
        }
        // For example an app that has just been hidden.
        if let openAppID, content.app(openAppID) == nil {
            self.openAppID = nil
        }
        if selectedID.flatMap({ content[$0] }) == nil {
            selectedID = visible.map { .collection($0.id) } ?? content.bubbles.first?.id
        }
        showSelection()
    }

    /// The page "Switcher" has the same preview, but shows there how the switcher would open now.
    private func showSelection() {
        if app.settingsWindowModel.selectedTab == .collections {
            app.switcherPageModel.preview.focus = selectedID
        }
    }

    private func makeContent(visibleID: UUID?) -> BubbleContent {
        let isQuickAccessShown = app.switcherCoordinator.optionsController.currentEverywhereAppsDisplayMode != .hidden
        var bubbles = app.settings.configurations.map { collection in
            BubbleContent.Bubble(
                id: .collection(collection.id),
                name: collection.name,
                color: BubbleColor(of: collection),
                isVisible: collection.id == visibleID
            )
        }
        bubbles += [
            .init(
                id: .quickAccess,
                name: "Quick Access",
                note: isQuickAccessShown ? "in every collection" : "only found by search",
                color: .quickAccess
            ),
            .init(id: .searchOnly, name: "Only in search", note: "when you type", color: .searchOnly)
        ]
        let placed = appSettings.appsWithPlace()
        var apps = placed.map { BubbleContent.App(app: $0, bubbles: Set($0.places.map(BubbleID.place))) }
        let hidden = apps.filter { $0.bubbles == [.hidden] }
        if hiddenCount != hidden.count {
            hiddenCount = hidden.count
        }
        if showsHidden {
            bubbles.append(.init(id: .hidden, name: "Hidden", note: "never in the switcher", color: .hidden))
        } else {
            apps.removeAll { $0.bubbles == [.hidden] }
        }

        let unsorted = unsortedApps(besides: placed)
        if !unsorted.isEmpty {
            let name = SwitcherCollectionRow.unsortedName
            bubbles.append(.init(id: .unsorted, name: name, note: "running now", color: .unsorted))
            apps += unsorted.map { BubbleContent.App(app: $0, bubbles: [.unsorted]) }
        }
        apps.sort { $0.app.name.localizedStandardCompare($1.app.name) == .orderedAscending }
        return BubbleContent(bubbles: bubbles, apps: apps)
    }

    /// Running apps without a place, and an app that has just lost its last one while its options are open.
    private func unsortedApps(besides placed: [SettingsApp]) -> [SettingsApp] {
        let running = appSettings.appsWithoutPlace()
        guard let changed = appSettings.lastChangedApp, changed.id == openAppID,
              !(placed + running).contains(where: { $0.id == changed.id }) else {
            return running
        }
        return running + [changed]
    }

    // MARK: Arranging

    private func savedPlaces(of content: BubbleContent) -> ChosenPlaces {
        guard let saved = app.settings.bubblePlaces else {
            return ChosenPlaces()
        }
        let middles = content.bubbles.compactMap { bubble in
            bubble.id.settingsKey.flatMap { saved.places[$0] }.map { place in
                (bubble.id, CGPoint(x: min(max(place.x, 0), 1), y: min(max(place.y, 0), 1)))
            }
        }
        return ChosenPlaces(middles: Dictionary(uniqueKeysWithValues: middles), appSize: saved.appSize)
    }

    /// Somebody has moved a bubble. From now on, all of them stay where they are.
    func arrange(_ chosen: ChosenPlaces) {
        func rounded(_ part: Double) -> Double {
            (part * 100_000).rounded() / 100_000
        }
        var saved = app.settings.bubblePlaces ?? BubblePlaces(places: [:], appSize: 0)
        saved.appSize = rounded(chosen.appSize)
        for (id, middle) in chosen.middles {
            if let key = id.settingsKey {
                saved.places[key] = .init(x: rounded(middle.x), y: rounded(middle.y))
            }
        }
        setPlaces(saved)
    }

    /// The app arranges the bubbles again.
    func arrangeAutomatically() {
        setPlaces(nil)
    }

    private func setPlaces(_ places: BubblePlaces?) {
        let previous = app.settings.bubblePlaces
        app.settingsService.setBubblePlaces(places)
        guard app.settings.bubblePlaces != previous else {
            return
        }
        app.window?.undoManager?.registerUndo(withTarget: self) { $0.setPlaces(previous) }
        app.saveSettings()
        refresh()
    }

    // MARK: Choosing

    func select(_ id: BubbleID?) {
        selectedID = id.flatMap { content[$0]?.id } ?? visibleBubble ?? selectedID
        showSelection()
    }

    /// Somebody who opens the settings mostly wants to change what they see.
    func showVisibleCollection() {
        renamedID = nil
        openAppID = nil
        addingID = nil
        refresh()
        select(nil)
    }

    private var visibleBubble: BubbleID? {
        content.bubbles.first(where: \.isVisible)?.id
    }

    func toggleHidden() {
        showsHidden.toggle()
        refresh()
    }

    /// What the line below the switcher says. Without a text, it is about the page.
    func explain(_ text: String?) {
        app.switcherPageModel.preview.explain(text)
    }

    // MARK: Apps

    /// - Parameters:
    ///   - target: More than one bubble where they overlap, and none beside them.
    ///   - keeps: Whether the app also stays where it was.
    func drop(_ dropped: SettingsApp, on target: Set<BubbleID>, keeps: Bool) {
        let places = BubbleDrop.places(from: dropped.places, on: target, keeps: keeps)
        guard places != dropped.places else {
            return
        }
        if dropped.places == [.hidden], places.isEmpty {
            // It goes back to where it was before somebody has hidden it.
            appSettings.setPlace(.hidden, of: dropped, isOn: false)
        } else {
            appSettings.setPlaces(places, of: dropped)
        }
        if let first = content.bubbles.first(where: { target.contains($0.id) }), !target.contains(where: { $0 == selectedID }) {
            select(first.id)
        }
    }

    /// Adds an app from the list of a bubble, or takes it out again.
    func toggle(_ settingsApp: SettingsApp, in bubble: BubbleID) {
        if let place = bubble.place {
            appSettings.setPlace(place, of: settingsApp, isOn: !settingsApp.places.contains(place))
        }
    }

    // MARK: Collections

    /// The first time that a desktop would be added, the user decides about this and all later ones.
    /// - Parameter first: An app for the new collection.
    func add(with first: SettingsApp? = nil, keeps: Bool = false) {
        guard app.settings.automaticallyManageSpacesForCollections == nil,
              app.collectionDesktopsController.isDesktopMissingForNextCollection else {
            addNow(first, keeps)
            return
        }
        ask(.addDesktop(displayCount: app.displays.count)) { [weak self] answer in
            self?.app.systemController.setManagesDesktops(answer == 0)
            self?.addNow(first, keeps)
        }
    }

    private func addNow(_ first: SettingsApp?, _ keeps: Bool) {
        let like = index(of: selectedID?.collectionID) ?? index(of: visibleBubble?.collectionID)
        let id = app.collectionActionsController.addCollection(like: like)
        refresh()
        if let first {
            drop(first, on: [.collection(id)], keeps: keeps)
        }
        select(.collection(id))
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

    /// - Parameter offset: 1 for one row down in the switcher, -1 for one row up.
    func move(_ id: UUID, by offset: Int) {
        guard let index = index(of: id) else {
            return
        }
        // The service counts the position before the collection leaves its old one.
        let destination = offset > 0 ? index + offset + 1 : index + offset
        if let moved = try? app.settingsService.moveConfiguration(from: index, to: destination) {
            didChange("Moved \(moved.name).")
        }
    }

    func canMove(_ id: UUID, by offset: Int) -> Bool {
        index(of: id).map { app.settings.configurations.indices.contains($0 + offset) } ?? false
    }

    var canRemove: Bool {
        app.settings.configurations.count > 1
    }

    /// Asks first, because nobody can bring back which apps were in the collection. An empty one goes at once.
    func remove(_ id: UUID) {
        guard let bubble = content[.collection(id)] else {
            return
        }
        let actions = app.collectionActionsController
        let appCount = content.apps(in: bubble.id).count
        let desktopCount = app.collectionDesktopsController.ownDesktops(of: id).count
        if app.settings.automaticallyManageSpacesForCollections == nil, desktopCount > 0 {
            ask(.removeDesktops(of: bubble.name, appCount: appCount, count: desktopCount)) { [weak self] answer in
                self?.app.systemController.setManagesDesktops(answer == 0)
                actions.removeCollection(id, withDesktops: answer == 0)
            }
            return
        }
        let removesDesktops = app.settings.automaticallyManageSpacesForCollections == true
        let lostDesktopCount = removesDesktops ? desktopCount : 0
        guard appCount > 0 || lostDesktopCount > 0 else {
            actions.removeCollection(id, withDesktops: removesDesktops)
            return
        }
        ask(.remove(bubble.name, appCount: appCount, desktopCount: lostDesktopCount)) { _ in
            actions.removeCollection(id, withDesktops: removesDesktops)
        }
    }

    func switchTo(_ id: UUID) {
        if let index = index(of: id) {
            app.collectionActionsController.selectCollection(at: index)
        }
    }

    func showDesktops(of id: UUID) {
        app.desktopsPageModel.show(id)
        app.settingsWindowModel.selectTab(.desktops)
    }

    private func index(of id: UUID?) -> Int? {
        app.settings.configurations.firstIndex { $0.id == id }
    }

    private func didChange(_ message: String) {
        app.saveSettings()
        app.invalidateSwitcherPlacementStatusCache()
        app.settingsWindowCoordinator.refreshSelectedPage()
        refresh()
        app.logChange(message)
    }
}
