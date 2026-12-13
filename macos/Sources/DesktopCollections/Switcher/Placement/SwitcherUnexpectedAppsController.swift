import AppKit
import Foundation

final class SwitcherUnexpectedAppsController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func apply(_ snapshot: SwitcherPlacementSnapshot, refreshSelection: Bool) {
        let baseItems = app.switcherCoordinator.rows
            .flatMap(\.items)
            .filter { $0.collectionRole == .assigned && $0.application != nil }
        let everywhereItems = app.switcherCoordinator.everywhereItems
        let searchOnlyItems = app.switcherCoordinator.searchOnlyItems
        let runningEverywhereItems = everywhereItems.filter { $0.application != nil }
        let runningSearchOnlyItems = searchOnlyItems.filter { $0.application != nil }
        let candidates = deduplicatedItems(baseItems + runningEverywhereItems + runningSearchOnlyItems)
        let windowPerCollectionItemKeys = Set(everywhereItems.compactMap { item in
            app.collectionWindowController.usesWindowPerCollectionBehavior(item) ? item.dedupeKey : nil
        })
        let everywherePlan = SwitcherEverywhereWindowPlanner.plan(
            rows: app.switcherCoordinator.rows,
            everywhereItems: everywhereItems,
            windowPerCollectionItemKeys: windowPerCollectionItemKeys,
            openWindowItemKeys: snapshot.openWindowItemKeys,
            windowSpaceIDsByItemKey: snapshot.spaceIDsByItemKey,
            targetSpaceIDsByConfigurationID: snapshot.targetSpaceIDsByConfigurationID,
            sortItems: app.switcherCoordinator.appIdentityLookupController.sortSwitcherItems
        )
        app.switcherCoordinator.rows = everywherePlan.rows
        app.switcherCoordinator.everywhereItems = everywherePlan.everywhereItems
        let preparedSearchOnlyItems = searchOnlyItems.map { item in
            var prepared = item
            prepared.hasOpenNormalWindow = snapshot.openWindowItemKeys.contains(item.dedupeKey)
            prepared.openWindowConfigurationIDs = SwitcherSearchOnlyWindowPlanner.configurationIDs(
                containingAny: snapshot.openWindowSpaceIDsByItemKey[item.dedupeKey] ?? [],
                targetSpaceIDsByConfigurationID: snapshot.targetSpaceIDsByConfigurationID
            )
            return prepared
        }
        app.switcherCoordinator.searchOnlyItems = preparedSearchOnlyItems
        app.switcherCoordinator.rows = SwitcherSearchOnlyWindowPlanner.addingOpenItems(
            to: app.switcherCoordinator.rows,
            searchOnlyItems: preparedSearchOnlyItems,
            sortItems: app.switcherCoordinator.appIdentityLookupController.sortSwitcherItems
        )
        let spaceDescriptorsBySpaceID = switcherSpaceDescriptors()
        let everywhereItemKeys = Set(everywherePlan.everywhereItems.map(\.dedupeKey))
        app.switcherCoordinator.rows = SwitcherUnexpectedItemPlanner.addingUnexpectedItems(
            to: app.switcherCoordinator.rows,
            candidates: candidates,
            everywhereItemKeys: everywhereItemKeys,
            spaceIDsByItemKey: snapshot.spaceIDsByItemKey,
            targetSpaceIDsByConfigurationID: snapshot.targetSpaceIDsByConfigurationID,
            spaceDescriptorsBySpaceID: spaceDescriptorsBySpaceID,
            sortItems: app.switcherCoordinator.appIdentityLookupController.sortSwitcherItems
        )
        if refreshSelection {
            app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
        }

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
