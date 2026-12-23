import AppKit
import Foundation

final class CollectionActionsController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    @objc func addConfiguration(_ sender: Any?) {
        app.collectionsController.commitEditing()
        app.collectionsController.saveFieldsIntoSelectedConfiguration()

        _ = app.settingsService.addConfiguration(
            displays: assignmentDisplays,
            selectedConfiguration: app.collectionsController.selectedConfiguration
        )
        if app.settings.automaticallyManageSpacesForCollections == true {
            app.settingsService.resetDesktopAssignments(displays: assignmentDisplays)
        }
        app.saveSettings()
        app.refreshDesktopSpaceCache()
        app.collectionsController.refreshAll()
        app.collectionSpaceReconciler.reconcileAfterCollectionChange()
    }

    @objc func removeConfiguration(_ sender: Any?) {
        app.collectionsController.commitEditing()
        guard let index = app.collectionsController.selectedConfigurationIndex else {
            app.setStatus("Select a collection first.", isError: true)
            return
        }

        do {
            try app.settingsService.removeConfiguration(at: index)
        } catch SettingsMutationError.cannotRemoveLastCollection {
            app.setStatus("Keep at least one collection.")
            return
        } catch {
            app.setStatus("Select a collection first.", isError: true)
            return
        }

        if app.settings.automaticallyManageSpacesForCollections == true {
            app.settingsService.resetDesktopAssignments(displays: assignmentDisplays)
        }
        app.saveSettings()
        app.refreshDesktopSpaceCache()
        app.collectionsController.refreshAll()
        app.collectionSpaceReconciler.reconcileAfterCollectionChange(preferredRemovalIndex: index)
    }

    @objc func refreshDisplays(_ sender: Any?) {
        app.collectionsController.commitEditing()
        app.collectionsController.saveFieldsIntoSelectedConfiguration()
        app.collectionsController.reloadDisplays()
        app.settingsService.addMissingDisplayAssignments(displays: assignmentDisplays)
        app.saveSettings()
        app.refreshDesktopSpaceCache()
        app.collectionsController.refreshAll()
        app.setStatus("Displays refreshed.")
    }

    @objc func resetCollectionDesktopNumbers(_ sender: Any?) {
        app.collectionsController.commitEditing()
        app.collectionsController.reloadDisplays()

        let collectionCount = app.settingsService.resetDesktopAssignments(displays: assignmentDisplays)

        app.saveSettings()
        app.refreshDesktopSpaceCache()
        app.collectionsController.refreshAll()
        app.setStatus("Reset desktop numbers for \(collectionCount) collections.")
    }

    @objc func equalizeCollectionSpaces(_ sender: Any?) {
        app.collectionsController.commitEditing()
        app.collectionsController.saveFieldsIntoSelectedConfiguration()
        app.saveSettings()
        app.collectionsController.reloadDisplays(refreshSpaceCache: false)
        app.collectionsController.refreshAll()
        app.collectionSpaceReconciler.equalizeCurrentDisplayLayout()
    }

    @objc func saveConfiguration(_ sender: Any?) {
        app.collectionsController.commitEditing()
        app.collectionsController.saveFieldsIntoSelectedConfiguration()
        app.saveSettings()
        app.collectionsController.reloadCollectionTable()
        app.setStatus("Saved.")
    }

    @objc func applyConfiguration(_ sender: Any?) {
        app.collectionsController.commitEditing()
        app.collectionsController.saveFieldsIntoSelectedConfiguration()
        app.saveSettings()
        app.collectionsController.reloadCollectionTable()

        guard let configuration = app.collectionsController.selectedConfiguration else {
            app.setStatus("Select a collection first.", isError: true)
            return
        }

        apply(configuration: configuration)
    }

    func restoreCurrentCollection() {
        guard app.requireConsentedRuntime() else {
            return
        }
        guard !app.isCyclingCollection else {
            return
        }

        app.collectionsController.commitEditing()
        app.collectionsController.saveFieldsIntoSelectedConfiguration()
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
        app.collectionsController.saveFieldsIntoSelectedConfiguration()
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
        app.collectionsController.refreshAll()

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
