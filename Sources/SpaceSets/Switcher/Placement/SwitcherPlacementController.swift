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
        SpaceSetsProfiler.measure(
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
                detail = "\(item.name) is not running and SpaceSets could not resolve a launch target."
            }
            return SwitcherAppPlacementStatus(
                isMisplaced: false,
                note: "Not running",
                detail: detail
            )
        }

        return switcherPlacementStatusForRendering(
            application: application,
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

    func displayIDsContainingSwitcherWindows(for application: NSRunningApplication) -> Set<String> {
        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }

        return app.switcherCoordinator.placementService.displayIDsContainingWindows(
            for: application,
            context: switcherPlacementContext()
        )
    }

    func preferredDisplayIDForActivatedSwitcherWindow(for application: NSRunningApplication) -> String? {
        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }

        return app.switcherCoordinator.placementService.preferredDisplayIDForActivatedWindow(
            for: application,
            context: switcherPlacementContext()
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
                  self.app.switcherCoordinator.panel?.isVisible == true else {
                return
            }

            let profiler = SpaceSetsProfiler(
                "Switcher.refreshPlacementAfterShow",
                metadata: "rows=\(self.app.switcherCoordinator.rows.count)"
            )
            self.app.invalidateSwitcherPlacementStatusCache()
            profiler.measure("unexpected_apps") {
                self.app.switcherCoordinator.unexpectedAppsController.refreshUnexpectedlyPresentApps()
            }
            let displayedRows = self.app.switcherCoordinator.renderingController.displayedSwitcherRows()
            let appCount = displayedRows.reduce(0) { $0 + $1.row.items.count }
            for displayedRow in displayedRows {
                guard !displayedRow.row.isEverywhereRow else {
                    continue
                }
                for item in displayedRow.row.items {
                    guard let application = item.application else {
                        continue
                    }
                    _ = self.switcherPlacementStatus(
                        for: application,
                        configuration: displayedRow.row.configuration
                    )
                }
            }
            self.app.switcherCoordinator.renderingController.renderSwitcherItems()
            self.app.switcherCoordinator.renderingController.showSwitcherPanel()
            profiler.end("result=ok apps=\(appCount)")
        }
    }

    func switcherPlacementContext() -> SwitcherPlacementContext {
        SwitcherPlacementContext(
            spacesAPI: app.spacesAPI,
            displays: app.displays,
            desktopSpaceIDByDisplayID: app.desktopSpaceIDByDisplayID,
            managedDisplayIDByDisplayID: app.managedDisplayIDByDisplayID,
            monitorLabelForDisplayIndex: { index in
                monitorLabel(forDisplayAt: index)
            }
        )
    }
}
