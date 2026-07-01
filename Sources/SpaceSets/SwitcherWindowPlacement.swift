import AppKit
import Foundation

extension AppCoordinator {
    func switcherPlacementStatus(
        for application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus {
        return SpaceSetsProfiler.measure(
            "Switcher.placementStatus",
            thresholdMs: 4,
            metadata: "pid=\(application.processIdentifier) app=\"\(switcherAppName(for: application))\" collection=\"\(configuration.name)\""
        ) {
            if desktopSpaceIDByDisplayID.isEmpty || managedDisplayIDByDisplayID.isEmpty {
                refreshDesktopSpaceCache()
            }

            return switcherPlacementService.status(
                for: application,
                appName: switcherAppName(for: application),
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
        if shouldDeferMissingSwitcherPlacementStatus {
            return cachedSwitcherPlacementStatus(for: application, configuration: configuration) ??
                pendingSwitcherPlacementStatus(for: application, configuration: configuration)
        }

        return switcherPlacementStatus(for: application, configuration: configuration)
    }

    func cachedSwitcherPlacementStatus(
        for application: NSRunningApplication,
        configuration: DesktopConfiguration
    ) -> SwitcherAppPlacementStatus? {
        switcherPlacementService.cachedStatus(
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
            detail: "\(switcherAppName(for: application)): desktop placement is still being checked."
        )
    }

    func scheduleSwitcherPlacementStatusRefresh() {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.switcherPanel?.isVisible == true else {
                return
            }

            let displayedRows = self.displayedSwitcherRows()
            let profiler = SpaceSetsProfiler(
                "Switcher.refreshPlacementAfterShow",
                metadata: "displayedRows=\(displayedRows.count)"
            )
            let appCount = displayedRows.reduce(0) { $0 + $1.row.items.count }
            self.invalidateSwitcherPlacementStatusCache()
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
            self.renderSwitcherItems()
            self.showSwitcherPanel()
            profiler.end("result=ok apps=\(appCount)")
        }
    }

    @discardableResult
    func activateApplicationForSwitcher(
        _ application: NSRunningApplication,
        updateStatusOnFailure: Bool = false
    ) -> Bool {
        let activated = application.activate(options: [.activateAllWindows])
        if !activated && updateStatusOnFailure {
            setStatus("Could not activate \(switcherAppName(for: application)).", isError: true)
        }
        return activated
    }

    func waitForWindow(
        _ windowID: WindowID,
        toReach targetSpaceID: SpaceID,
        timeout: TimeInterval = 0.55
    ) -> [SpaceID]? {
        switcherPlacementService.waitForWindow(
            windowID,
            toReach: targetSpaceID,
            spacesAPI: spacesAPI,
            timeout: timeout
        )
    }

    func formatSpaceIDs(_ spaceIDs: [SpaceID]?) -> String {
        switcherPlacementService.formatSpaceIDs(spaceIDs)
    }

    func switcherPlacementContext() -> SwitcherPlacementContext {
        SwitcherPlacementContext(
            spacesAPI: spacesAPI,
            displays: displays,
            desktopSpaceIDByDisplayID: desktopSpaceIDByDisplayID,
            managedDisplayIDByDisplayID: managedDisplayIDByDisplayID,
            monitorLabelForDisplayIndex: { [weak self] index in
                self?.monitorLabel(forDisplayAt: index) ?? "M\(index + 1)"
            }
        )
    }
}
