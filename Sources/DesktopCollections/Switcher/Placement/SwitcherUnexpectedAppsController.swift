import AppKit
import Foundation

final class SwitcherUnexpectedAppsController {
    private unowned let app: AppCoordinator
    private let windowStateService = ApplicationWindowFocusService()

    init(app: AppCoordinator) {
        self.app = app
    }

    func refreshUnexpectedlyPresentApps() {
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return
        }
        if app.desktopSpaceIDByDisplayID.isEmpty || app.managedDisplayIDByDisplayID.isEmpty {
            app.refreshDesktopSpaceCache()
        }

        let baseItems = app.switcherCoordinator.rows
            .flatMap(\.items)
            .filter { $0.collectionRole == .assigned && $0.application != nil }
        let everywhereItems = app.switcherCoordinator.everywhereItems
        let runningEverywhereItems = everywhereItems
            .filter { $0.application != nil }
        let candidates = deduplicatedItems(baseItems + runningEverywhereItems)
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()

        var windowsByProcessID: [pid_t: SwitcherKnownWindows] = [:]
        var spaceIDsByItemKey: [String: Set<SpaceID>] = [:]
        var openWindowItemKeys = Set<String>()
        for item in candidates {
            guard let application = item.application else {
                continue
            }
            let processID = application.processIdentifier
            let windows = windowsByProcessID[processID] ??
                app.switcherCoordinator.placementService.knownWindows(
                    for: application,
                    context: context
                )
            windowsByProcessID[processID] = windows
            spaceIDsByItemKey[item.dedupeKey] = windows.spaceIDs
            let hasOpenWindow = windowStateService.hasOpenNormalWindow(processID: processID) ?? !windows.ids.isEmpty
            if hasOpenWindow {
                openWindowItemKeys.insert(item.dedupeKey)
            }
        }

        let targetSpaceIDsByConfigurationID = Dictionary(uniqueKeysWithValues:
            app.switcherCoordinator.rows
                .filter { !$0.isEverywhereRow }
                .map { row in
                    (
                        row.configuration.id,
                        app.switcherCoordinator.placementService.targetSpaceIDs(
                            for: row.configuration,
                            context: context
                        )
                    )
                }
        )
        let windowPerCollectionItemKeys = Set(everywhereItems.compactMap { item in
            app.collectionWindowController.usesWindowPerCollectionBehavior(item) ? item.dedupeKey : nil
        })
        let everywherePlan = SwitcherEverywhereWindowPlanner.plan(
            rows: app.switcherCoordinator.rows,
            everywhereItems: everywhereItems,
            windowPerCollectionItemKeys: windowPerCollectionItemKeys,
            openWindowItemKeys: openWindowItemKeys,
            windowSpaceIDsByItemKey: spaceIDsByItemKey,
            targetSpaceIDsByConfigurationID: targetSpaceIDsByConfigurationID,
            sortItems: app.switcherCoordinator.appIdentityLookupController.sortSwitcherItems
        )
        app.switcherCoordinator.rows = everywherePlan.rows
        app.switcherCoordinator.everywhereItems = everywherePlan.everywhereItems
        let spaceDescriptorsBySpaceID = switcherSpaceDescriptors()
        let everywhereItemKeys = Set(everywherePlan.everywhereItems.map(\.dedupeKey))
        app.switcherCoordinator.rows = SwitcherUnexpectedItemPlanner.addingUnexpectedItems(
            to: app.switcherCoordinator.rows,
            candidates: candidates,
            everywhereItemKeys: everywhereItemKeys,
            spaceIDsByItemKey: spaceIDsByItemKey,
            targetSpaceIDsByConfigurationID: targetSpaceIDsByConfigurationID,
            spaceDescriptorsBySpaceID: spaceDescriptorsBySpaceID,
            sortItems: app.switcherCoordinator.appIdentityLookupController.sortSwitcherItems
        )
        app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()

        let unexpectedCount = app.switcherCoordinator.rows
            .flatMap(\.items)
            .filter { $0.collectionRole == .unexpectedlyPresent }
            .count
        desktopCollectionsDebugLog(
            "refreshed unexpectedly present switcher apps count=\(unexpectedCount)",
            category: "Switcher"
        )
    }

    private func deduplicatedItems(_ items: [SwitcherItem]) -> [SwitcherItem] {
        var seen: Set<String> = []
        return items.filter { seen.insert($0.dedupeKey).inserted }
    }

    private func switcherSpaceDescriptors() -> [SpaceID: SwitcherUnexpectedSpaceDescriptor] {
        var descriptors: [SpaceID: SwitcherUnexpectedSpaceDescriptor] = [:]
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()
        for (displayIndex, display) in app.displays.enumerated() {
            let monitorLabel = context.monitorLabelForDisplayIndex(displayIndex)
            for (desktopNumber, spaceID) in app.desktopSpaceIDByDisplayID[display.id] ?? [:] {
                descriptors[spaceID] = SwitcherUnexpectedSpaceDescriptor(
                    displayID: display.id,
                    label: "\(monitorLabel) \(context.desktopLabelForNumber(desktopNumber))",
                    order: displayIndex * 1_000 + desktopNumber
                )
            }
        }
        return descriptors
    }
}
