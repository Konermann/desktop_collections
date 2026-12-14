import AppKit
import Foundation

final class SwitcherPlacementController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func switcherPlacementStatus(
        for application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus {
        DesktopCollectionsProfiler.measure(
            "Switcher.placementStatus",
            thresholdMs: 4,
            metadata: "pid=\(application.processIdentifier) app=\"\(app.switcherCoordinator.appIdentityLookupController.switcherAppName(for: application))\" collection=\"\(configuration.name)\""
        ) {
            if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
                app.refreshDesktopSpaceCache()
            }

            return app.switcherCoordinator.placementService.status(
                for: application,
                appName: app.switcherCoordinator.appIdentityLookupController.switcherAppName(for: application),
                configuration: configuration,
                context: switcherPlacementContext()
            )
        }
    }

    func switcherPlacementStatusForRendering(
        item: SwitcherItem,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus {
        guard let application = item.application else {
            let detail: String
            if let launchURL = item.launchURL {
                detail = "\(item.name) is not running. Activate it to launch \(launchURL.path)."
            } else {
                detail = "\(item.name) is not running and Desktop Collections could not resolve a launch target."
            }
            return SwitcherAppPlacementStatus(
                isMisplaced: false,
                note: "Not running",
                detail: detail
            )
        }

        let status = switcherPlacementStatusForRendering(
            application: application,
            configuration: configuration
        )
        return placementStatusForWindowPerCollectionApp(
            status,
            item: item,
            configuration: configuration
        )
    }

    func switcherPlacementStatusForRendering(
        application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus {
        if app.switcherCoordinator.shouldDeferMissingPlacementStatus {
            return cachedSwitcherPlacementStatus(for: application, configuration: configuration) ??
                pendingSwitcherPlacementStatus(for: application, configuration: configuration)
        }

        return switcherPlacementStatus(for: application, configuration: configuration)
    }

    func cachedSwitcherPlacementStatus(
        for application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus? {
        app.switcherCoordinator.placementService.cachedStatus(
            for: application,
            configuration: configuration
        )
    }

    func pendingSwitcherPlacementStatus(
        for application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus {
        SwitcherAppPlacementStatus(
            isMisplaced: false,
            note: "",
            detail: "\(app.switcherCoordinator.appIdentityLookupController.switcherAppName(for: application)): desktop placement is still being checked."
        )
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

    func hasMissingDisplayedPlacementStatus() -> Bool {
        for displayedRow in app.switcherCoordinator.renderingController.displayedSwitcherRows() {
            guard !displayedRow.row.isEverywhereRow else {
                continue
            }
            for item in displayedRow.row.items {
                guard let application = item.application else {
                    continue
                }
                if cachedSwitcherPlacementStatus(
                    for: application,
                    configuration: displayedRow.row.configuration
                ) == nil {
                    return true
                }
            }
        }
        return false
    }

    func finishVisiblePlacementRefresh() {
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return
        }

        let displayedRows = app.switcherCoordinator.renderingController.displayedSwitcherRows()
        for displayedRow in displayedRows {
            guard !displayedRow.row.isEverywhereRow else {
                continue
            }
            for item in displayedRow.row.items {
                guard let application = item.application else {
                    continue
                }
                _ = switcherPlacementStatus(
                    for: application,
                    configuration: displayedRow.row.configuration
                )
            }
        }
        app.switcherCoordinator.renderingController.renderSwitcherItems()
        app.switcherCoordinator.renderingController.showSwitcherPanel()
    }

    func switcherPlacementContext() -> SwitcherPlacementContext {
        SwitcherPlacementContext(
            spacesAPI: app.spacesAPI,
            displays: app.displays,
            desktopSpaceIDByDisplayID: app.desktopSpaceIDByDisplayID,
            managedDisplayIDByDisplayID: app.managedDisplayIDByDisplayID,
            monitorLabelForDisplayIndex: { index in
                self.app.workspaceNaming.monitorLabel(forDisplayAt: index)
            },
            desktopLabelForNumber: { desktopNumber in
                self.app.workspaceNaming.desktopLabel(desktopNumber)
            },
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

    private func placementStatusForWindowPerCollectionApp(
        _ status: SwitcherAppPlacementStatus,
        item: SwitcherItem,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus {
        guard status.isMisplaced,
              app.collectionWindowController.usesWindowPerCollectionBehavior(item) else {
            return status
        }

        return CollectionWindowPolicy.placementStatus(
            from: status,
            appName: item.name,
            collectionName: configuration.name
        )
    }
}
