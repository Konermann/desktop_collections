import AppKit
import Foundation

final class SwitcherUnexpectedAppsController {
    private unowned let app: AppCoordinator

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
            .filter { $0.application != nil }
        let candidates = deduplicatedItems(baseItems + everywhereItems)
        let context = app.switcherCoordinator.placementController.switcherPlacementContext()

        var spaceIDsByProcessID: [pid_t: Set<SpaceID>] = [:]
        var spaceIDsByItemKey: [String: Set<SpaceID>] = [:]
        for item in candidates {
            guard let application = item.application else {
                continue
            }
            let processID = application.processIdentifier
            let spaceIDs = spaceIDsByProcessID[processID] ??
                app.switcherCoordinator.placementService.knownWindowSpaceIDs(
                    for: application,
                    context: context
                )
            spaceIDsByProcessID[processID] = spaceIDs
            spaceIDsByItemKey[item.dedupeKey] = spaceIDs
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
        let spaceDescriptorsBySpaceID = switcherSpaceDescriptors()
        let everywhereItemKeys = Set(everywhereItems.map(\.dedupeKey))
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
        spacesetsDebugLog(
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
