import AppKit

/// Adds and removes desktops for the collections. Only one change runs at a time, because each one changes the
/// numbers of other desktops. Whatever is wanted in the meantime follows when it has ended.
final class CollectionDesktopsController {
    private struct Wishes {
        /// Collections that should have a desktop of their own on each display.
        var collections: Set<UUID> = []
        var unwanted: Set<SpaceID> = []
        /// Whether all desktops without a collection should go.
        var removesUnused = false
        /// For a change that the page does not show by itself.
        var message = ""
    }

    private unowned let app: AppCoordinator
    lazy var changer = DesktopChanger(spaces: app.spacesAPI)
    private var wishes = Wishes()
    private var added: [SpaceID] = []
    private(set) var isChanging = false

    init(app: AppCoordinator) {
        self.app = app
    }

    // MARK: What the desktops are like

    /// Whether a new collection would have to share a desktop.
    var isDesktopMissingForNextCollection: Bool {
        let desktops = app.desktopSpaceIDByDisplayID
        return CollectionDesktops.free(beside: app.settings.configurations, in: desktops).count < desktops.count
    }

    /// The desktops that go together with a collection.
    func ownDesktops(of id: UUID) -> [SpaceID] {
        let collections = app.settings.configurations
        return collections.first { $0.id == id }.map {
            CollectionDesktops.own(of: $0, beside: collections.filter { $0.id != id }, in: app.desktopSpaceIDByDisplayID)
        } ?? []
    }

    /// What has to change so that every collection has exactly one desktop on each display.
    struct Match: Equatable {
        /// Desktops that the app adds, or gives to a collection that shares one so far.
        var sharedDesktops: Int
        var leftOverDesktops: Int
    }

    /// Nothing if every collection has its own desktops already.
    var missingMatch: Match? {
        var collections = app.settings.configurations
        let desktops = app.desktopSpaceIDByDisplayID
        let before = collections
        let added = CollectionDesktops.separate(Set(collections.map(\.id)), of: &collections, in: desktops)
        let moved = zip(before, collections).map { old, new in
            new.assignments.filter { old.assignments[$0.key] != $0.value }.count
        }
        let match = Match(
            sharedDesktops: added.values.reduce(0, +) + moved.reduce(0, +),
            leftOverDesktops: CollectionDesktops.unused(beside: collections, in: desktops).values.map(\.count).reduce(0, +)
        )
        return match == Match(sharedDesktops: 0, leftOverDesktops: 0) ? nil : match
    }

    /// How many desktops would go if every collection had exactly one on each display.
    var leftOverDesktopCount: Int {
        missingMatch?.leftOverDesktops ?? 0
    }

    // MARK: Wishes

    func giveOwnDesktops(to id: UUID) {
        wishes.collections.insert(id)
        changeDesktops()
    }

    func remove(_ desktops: [SpaceID]) {
        wishes.unwanted.formUnion(desktops)
        changeDesktops()
    }

    /// Makes as many desktops as there are collections. Collections keep the desktops they have.
    func match() {
        wishes.collections.formUnion(app.settings.configurations.map(\.id))
        wishes.removesUnused = true
        wishes.message = "Every collection has a desktop of its own."
        changeDesktops()
    }

    // MARK: Changes

    private func changeDesktops() {
        guard !isChanging else {
            return
        }
        let desktops = app.desktopSpaceIDByDisplayID
        let additions = CollectionDesktops.separate(
            wishes.collections,
            of: &app.settings.configurations,
            in: desktops
        )
        let unused = CollectionDesktops.unused(beside: app.settings.configurations, in: desktops).values.flatMap(\.values)
        let removals = unused.filter { wishes.removesUnused || wishes.unwanted.contains($0) }
        wishes.unwanted = []
        wishes.removesUnused = false
        guard !additions.isEmpty || !removals.isEmpty else {
            finish(problems: [])
            return
        }

        if removals.contains(where: changer.isVisible) {
            // macOS keeps a desktop that is visible.
            app.collectionActionsController.selectCollection(at: app.collectionsController.selectedConfigurationIndex ?? 0)
        }
        app.setStatus(removals.isEmpty ? "Adding desktops..." : additions.isEmpty ? "Removing desktops..." : "Changing desktops...")
        isChanging = true
        changer.perform(.init(additions: additions, removals: removals.sorted())) { [weak self] result in
            self?.didChange(result)
        }
    }

    private func didChange(_ result: DesktopChanger.Result) {
        isChanging = false
        app.refreshDesktopSpaceCache()
        added += result.added.values.flatMap { $0 }
        var problems = result.problems
        if added.contains(where: { number(of: $0) == nil }) {
            problems.append("macOS does not list the new desktops.")
        }
        problems.isEmpty ? changeDesktops() : finish(problems: problems)
    }

    private func number(of spaceID: SpaceID) -> Int? {
        app.desktopSpaceIDByDisplayID.values.lazy.compactMap { $0.number(of: spaceID) }.first
    }

    private func finish(problems: [String]) {
        let numbers = added.compactMap(number)
        // Who lets the app add desktops also wants to go there.
        DesktopShortcuts.turnOn(numbers)
        let last = DesktopShortcuts.desktops.upperBound
        let message = wishes.message
        wishes = Wishes()
        added = []
        app.saveSettings()
        app.settingsWindowCoordinator.refreshIfVisible()
        // Mission Control and a switch to another desktop leave the window behind.
        if let window = app.window, window.isVisible, !window.isOnActiveSpace {
            window.makeKeyAndOrderFront(nil)
        }

        if !problems.isEmpty {
            app.setStatus("Not all desktops could be changed. \(problems.joined(separator: " "))", isError: true)
        } else if let number = numbers.max(), number > last {
            app.setStatus(
                "The app cannot switch to desktop \(number), because macOS has shortcuts for \(last) desktops only.",
                isError: true
            )
        } else {
            app.setStatus(message)
        }
    }
}
