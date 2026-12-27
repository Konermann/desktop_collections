import AppKit
import Foundation

final class SwitcherUnexpectedAppsController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func apply(_ snapshot: SwitcherPlacementSnapshot, refreshSelection: Bool) {
        let selectedItem = app.switcherCoordinator.inputSelectionController.selectedSwitcherItem()
        let baseItems = app.switcherCoordinator.rows
            .flatMap(\.items)
            .filter { $0.collectionRole == .assigned && $0.application != nil }
        let everywhereItems = app.switcherCoordinator.everywhereItems
        let searchOnlyItems = app.switcherCoordinator.searchOnlyItems
        let runningEverywhereItems = everywhereItems.filter { $0.application != nil }
        let runningSearchOnlyItems = searchOnlyItems.filter { $0.application != nil }
        // A window on all desktops would bring its app into every collection, although nobody has put it there.
        let unsortedItems = app.switcherCoordinator.rows.unsortedItems.filter { item in
            let windows = item.application.flatMap { snapshot.knownWindowsByProcessID[$0.facts.processID] }
            return windows.map(app.switcherCoordinator.placementController.areOnAllDesktops) != true
        }
        let candidates = deduplicatedItems(
            baseItems + runningEverywhereItems + runningSearchOnlyItems + unsortedItems
        )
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
            prepared.openWindowConfigurationIDs = SwitcherSearchOnlyWindowPlanner.configurationIDs(
                containingAny: snapshot.openWindowSpaceIDsByItemKey[item.dedupeKey] ?? [],
                targetSpaceIDsByConfigurationID: snapshot.targetSpaceIDsByConfigurationID
            )
            return prepared
        }
        app.switcherCoordinator.searchOnlyItems = preparedSearchOnlyItems
        for row in app.switcherCoordinator.rows.indices where app.switcherCoordinator.rows[row].kind == .unsorted {
            for index in app.switcherCoordinator.rows[row].items.indices {
                let key = app.switcherCoordinator.rows[row].items[index].dedupeKey
                app.switcherCoordinator.rows[row].items[index].openWindowConfigurationIDs =
                    SwitcherSearchOnlyWindowPlanner.configurationIDs(
                        containingAny: snapshot.spaceIDsByItemKey[key] ?? [],
                        targetSpaceIDsByConfigurationID: snapshot.targetSpaceIDsByConfigurationID
                    )
            }
        }
        app.switcherCoordinator.rows = SwitcherSearchOnlyWindowPlanner.addingOpenItems(
            to: app.switcherCoordinator.rows,
            searchOnlyItems: preparedSearchOnlyItems,
            sortItems: app.switcherCoordinator.appIdentityLookupController.sortSwitcherItems
        )
        let everywhereItemKeys = Set(everywherePlan.everywhereItems.map(\.dedupeKey))
        app.switcherCoordinator.rows = SwitcherUnexpectedItemPlanner.addingUnexpectedItems(
            to: app.switcherCoordinator.rows,
            candidates: candidates,
            everywhereItemKeys: everywhereItemKeys,
            spaceIDsByItemKey: snapshot.spaceIDsByItemKey,
            targetSpaceIDsByConfigurationID: snapshot.targetSpaceIDsByConfigurationID,
            sortItems: app.switcherCoordinator.appIdentityLookupController.sortSwitcherItems
        )
        if refreshSelection {
            app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
            // Apps that appear only now must not push another app under the selection.
            if let selectedItem, let index = app.switcherCoordinator.items.firstIndex(where: {
                $0.dedupeKey == selectedItem.dedupeKey
            }) {
                app.switcherCoordinator.selectedIndex = index
            }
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
}
