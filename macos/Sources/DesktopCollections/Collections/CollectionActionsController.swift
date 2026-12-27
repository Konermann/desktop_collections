import AppKit
import Foundation

final class CollectionActionsController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    // MARK: Adding and removing

    /// Adds a collection without switching to it. It takes free desktops, or new ones if the user agreed to that.
    /// - Parameter index: The collection whose desktops it shares otherwise.
    func addCollection(like index: Int?) -> UUID {
        app.collectionsController.commitEditing()
        app.updateDesktopSpaceMap()
        // During a change, the free desktops are the new ones, and other collections wait for them.
        let free = app.collectionDesktopsController.isChanging
            ? [:]
            : CollectionDesktops.free(beside: app.settings.configurations, in: app.desktopSpaceIDByDisplayID)
        let shared = index.map { app.settings.configurations[$0].assignments } ?? [:]
        let added = app.settingsService.addConfiguration(assignments: shared.merging(free) { _, free in free })
        didChangeCollections()
        app.logChange("Added \(added.name).")
        if app.settings.automaticallyManageSpacesForCollections == true {
            app.collectionDesktopsController.giveOwnDesktops(to: added.id)
        }
        return added.id
    }

    /// - Parameter withDesktops: Whether desktops that no other collection uses go too.
    func removeCollection(_ id: UUID, withDesktops: Bool) {
        app.collectionsController.commitEditing()
        app.updateDesktopSpaceMap()
        guard let index = app.settings.configurations.firstIndex(where: { $0.id == id }) else {
            return
        }
        let name = app.settings.configurations[index].name
        let desktops = withDesktops ? app.collectionDesktopsController.ownDesktops(of: id) : []
        do {
            try app.settingsService.removeConfiguration(at: index)
        } catch {
            app.setStatus("Keep at least one collection.", isError: true)
            return
        }
        didChangeCollections()
        app.logChange("Removed \(name).")
        if !desktops.isEmpty {
            app.collectionDesktopsController.remove(desktops)
        }
    }

    private func didChangeCollections() {
        app.saveSettings()
        app.refreshDesktopSpaceCache()
        app.settingsWindowCoordinator.refreshSelectedPage()
    }

    // MARK: Desktops

    func refreshDisplays() {
        app.collectionsController.commitEditing()
        app.collectionsController.reloadDisplays()
        app.settingsWindowCoordinator.refreshSelectedPage()
        app.setStatus("Displays refreshed.")
    }

    func resetCollectionDesktopNumbers() {
        app.collectionsController.commitEditing()
        app.collectionsController.reloadDisplays()
        app.settingsService.resetDesktopAssignments(displays: app.displays, desktops: app.desktopSpaceIDByDisplayID)
        didChangeCollections()
        app.setStatus("The first collection has the first desktop of each display again, and so on.")
    }

    // MARK: Switching

    func restoreCurrentCollection() {
        guard app.requireConsentedRuntime() else {
            return
        }
        guard !app.isCyclingCollection else {
            return
        }

        app.collectionsController.commitEditing()
        app.saveSettings()

        guard let configuration = app.collectionsController.selectedConfiguration else {
            app.setStatus("Select a collection first.", isError: true)
            return
        }

        desktopCollectionsDebugLog(
            "restore current collection \(configuration.name) assignments=\(app.collectionsController.desktopSummary(for: configuration))",
            category: "Collections"
        )
        apply(configuration: configuration)
    }

    @objc func cyclePreviousCollection(_ sender: Any?) {
        cycleCollection(delta: -1)
    }

    @objc func cycleNextCollection(_ sender: Any?) {
        cycleCollection(delta: 1)
    }

    func cycleCollection(delta: Int) {
        activateCollection(
            selection: { [unowned self] in
                let currentIndex = app.collectionsController.selectedConfigurationIndex ?? 0
                return try app.settingsService.cycleConfiguration(from: currentIndex, delta: delta)
            },
            failureMessage: "Create a collection first."
        )
    }

    func selectCollection(at index: Int) {
        activateCollection(
            selection: { [unowned self] in
                try app.settingsService.selectConfiguration(at: index)
            },
            failureMessage: "Collection \(index + 1) does not exist."
        )
    }

    private func activateCollection(
        selection: () throws -> DesktopConfiguration,
        failureMessage: String
    ) {
        guard app.requireConsentedRuntime() else {
            return
        }
        guard !app.isCyclingCollection else {
            return
        }

        app.collectionsController.commitEditing()
        guard !app.settings.configurations.isEmpty else {
            app.setStatus("Create a collection first.", isError: true)
            return
        }

        let configuration: DesktopConfiguration
        do {
            configuration = try selection()
        } catch {
            app.setStatus(failureMessage, isError: true)
            return
        }
        app.saveSettings()
        app.settingsWindowCoordinator.refreshIfVisible()

        app.isCyclingCollection = true
        defer {
            app.isCyclingCollection = false
        }

        app.switcherCoordinator.transitionController.cancel()
        apply(configuration: configuration)
    }

    func apply(configuration: DesktopConfiguration) {
        do {
            try SpaceSwitcher.apply(
                configuration: configuration,
                displays: app.displays
            )
            let unreachable = SpaceSwitcher.unreachableDesktops(configuration: configuration, displays: app.displays)
            guard unreachable.isEmpty else {
                app.setStatus(
                    "Applied \(configuration.name) except for desktop \(unreachable.map(String.init).joined(separator: ", ")). macOS has shortcuts for desktops 1 to 20 only.",
                    isError: true
                )
                return
            }
            app.setStatus("Applied \(configuration.name): \(app.collectionsController.desktopSummary(for: configuration)).")
        } catch {
            app.setStatus(error.localizedDescription, isError: true)
        }
    }
}
