import AppKit
import Foundation

final class SwitcherPlacementController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    /// What the tile of an app says. Most of the time this is already known.
    func status(
        for item: SwitcherItem,
        in row: SwitcherCollectionRow,
        opensWindowPerCollection: Bool
    ) -> SwitcherAppPlacementStatus {
        let here = app.switcherCoordinator.collectionID(of: row)
        let target = item.searchTargetConfigurationID.flatMap { id in
            app.switcherCoordinator.rows.first { $0.isCollection && $0.configuration.id == id }
        }
        let isElsewhere = target.map { $0.configuration.id != here } ?? false
        func windows(seenFrom collectionID: UUID) -> SwitcherAppPlacementStatus? {
            item.application.map { windowStatus(of: $0, in: collectionID) }
        }
        // Choosing an app without a place leads to its window, unless it opens another one here.
        // Seen from nowhere, it names the collection with that window.
        let hasNoPlace = row.kind == .unsorted && item.collectionRole == .unsorted
        let opensWindow = opensWindowPerCollection && (!hasNoPlace || windows(seenFrom: here)?.mark == .red)
        let viewpoint = target?.configuration.id ?? (hasNoPlace && !opensWindow ? row.configuration.id : here)
        return SwitcherTileStatus.status(
            for: item,
            in: isElsewhere ? row : target ?? row,
            windows: windows(seenFrom: viewpoint),
            searchTarget: isElsewhere ? target?.configuration.name : nil,
            opensWindowPerCollection: opensWindow
        )
    }

    private func windowStatus(
        of application: NSRunningApplication,
        in collectionID: UUID
    ) -> SwitcherAppPlacementStatus {
        let placementService = app.switcherCoordinator.placementService
        if app.switcherCoordinator.shouldDeferMissingPlacementStatus {
            // Asking macOS would delay the switcher. The windows follow as soon as they are known.
            return placementService.cachedStatus(for: application, in: collectionID) ??
                SwitcherAppPlacementStatus(note: "")
        }
        return DesktopCollectionsProfiler.measure(
            "Switcher.placementStatus",
            thresholdMs: 4,
            metadata: "pid=\(application.facts.processID)"
        ) {
            if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
                app.refreshDesktopSpaceCache()
                updateNames()
            }
            return placementService.status(
                for: application,
                in: collectionID,
                context: switcherPlacementContext()
            )
        }
    }

    /// Displays, desktops and collections can change between two drawings.
    func updateNames() {
        app.switcherCoordinator.placementService.formatter = statusFormatter()
    }

    private func statusFormatter() -> SwitcherPlacementStatusFormatter {
        let context = switcherPlacementContext()
        return SwitcherPlacementStatusFormatter(
            displays: app.displays.map { display in
                SwitcherPlacementStatusFormatter.Display(
                    name: app.workspaceNaming.displayName(display),
                    spaceIDs: app.desktopSpaceIDByDisplayID[display.id] ?? [:]
                )
            },
            collections: app.settings.configurations.map { configuration in
                SwitcherPlacementStatusFormatter.Collection(
                    id: configuration.id,
                    name: configuration.name,
                    spaceIDs: app.switcherCoordinator.placementService.targetSpaceIDs(
                        for: configuration,
                        context: context
                    )
                )
            },
            desktopNames: app.settings.desktopNames ?? [:]
        )
    }

    func hasWindowOnAllDesktops(_ application: NSRunningApplication) -> Bool {
        areOnAllDesktops(app.switcherCoordinator.placementService.knownWindows(
            for: application,
            context: switcherPlacementContext()
        ))
    }

    func areOnAllDesktops(_ windows: SwitcherKnownWindows) -> Bool {
        windows.spaceIDsByWindowID.values.contains(where: statusFormatter().isOnAllDesktops)
    }

    func switcherWindowPresence(
        for application: NSRunningApplication,
        in configuration: DesktopConfiguration
    ) -> SwitcherCollectionWindowPresence {
        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }

        return app.switcherCoordinator.placementService.windowPresence(
            for: application,
            in: configuration,
            context: switcherPlacementContext()
        )
    }

    func scheduleSwitcherPlacementStatusRefresh() {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.app.switcherCoordinator.renderer.panel?.isVisible == true else {
                return
            }

            self.app.switcherCoordinator.placementSnapshotController.refreshForVisibleSwitcher()
        }
    }

    func finishVisiblePlacementRefresh() {
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return
        }
        app.switcherCoordinator.renderingController.renderSwitcherItems()
        app.switcherCoordinator.renderingController.showSwitcherPanel()
    }

    func switcherPlacementContext() -> SwitcherPlacementContext {
        SwitcherPlacementContext(
            spacesAPI: app.spacesAPI,
            displays: app.displays,
            desktopSpaceIDByDisplayID: app.desktopSpaceIDByDisplayID,
            resolveWindowSpaces: { windowID, rawSpaceIDs in
                self.app.spaceService.fullscreenSpaceStore.resolveWindowSpaces(
                    windowID: windowID,
                    rawSpaceIDs: rawSpaceIDs
                )
            },
            observeManagedDisplays: { managedDisplays in
                self.app.spaceService.observeManagedDisplays(managedDisplays)
            }
        )
    }
}
