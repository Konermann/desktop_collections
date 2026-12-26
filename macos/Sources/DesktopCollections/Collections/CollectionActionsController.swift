import AppKit
import Foundation

final class CollectionActionsController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    /// Adds a collection without switching to it.
    /// - Parameter index: The collection whose desktops the new one shares if there are no others left.
    func addCollection(like index: Int?) -> UUID {
        app.collectionsController.commitEditing()
        let added = app.settingsService.addConfiguration(
            displays: assignmentDisplays,
            template: index.map { app.settings.configurations[$0] }
        )
        didChangeCollections()
        app.collectionSpaceReconciler.reconcileAfterCollectionChange()
        return added.id
    }

    func removeCollection(_ id: UUID) {
        app.collectionsController.commitEditing()
        guard let index = app.settings.configurations.firstIndex(where: { $0.id == id }) else {
            return
        }
        let name = app.settings.configurations[index].name
        do {
            try app.settingsService.removeConfiguration(at: index)
        } catch {
            app.setStatus("Keep at least one collection.", isError: true)
            return
        }
        didChangeCollections()
        app.logChange("Removed \(name).")
        app.collectionSpaceReconciler.reconcileAfterCollectionChange(preferredRemovalIndex: index)
    }

    private func didChangeCollections() {
        if app.settings.automaticallyManageSpacesForCollections == true {
            app.settingsService.resetDesktopAssignments(displays: assignmentDisplays)
        }
        app.saveSettings()
        app.refreshDesktopSpaceCache()
        app.settingsWindowCoordinator.refreshSelectedPage()
    }

    func refreshDisplays() {
        app.collectionsController.commitEditing()
        app.collectionsController.reloadDisplays()
        app.settingsService.addMissingDisplayAssignments(displays: assignmentDisplays)
        app.saveSettings()
        app.refreshDesktopSpaceCache()
        app.settingsWindowCoordinator.refreshSelectedPage()
        app.setStatus("Displays refreshed.")
    }

    func resetCollectionDesktopNumbers() {
        app.collectionsController.commitEditing()
        app.collectionsController.reloadDisplays()

        let collectionCount = app.settingsService.resetDesktopAssignments(displays: assignmentDisplays)

        app.saveSettings()
        app.refreshDesktopSpaceCache()
        app.settingsWindowCoordinator.refreshSelectedPage()
        app.setStatus("Reset desktop numbers for \(collectionCount) collections.")
    }

    func equalizeCollectionSpaces() {
        app.collectionsController.commitEditing()
        app.saveSettings()
        app.collectionsController.reloadDisplays(refreshSpaceCache: false)
        app.settingsWindowCoordinator.refreshSelectedPage()
        app.collectionSpaceReconciler.equalizeCurrentDisplayLayout()
    }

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

    private var assignmentDisplays: [DisplayInfo] {
        app.spaceService.nativeSpaceOrderedDisplays()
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
