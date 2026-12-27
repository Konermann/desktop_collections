import AppKit
import Foundation

final class SwitcherSearchController {
    private static let maximumQueryLength = 32
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    var isActive: Bool {
        !app.switcherCoordinator.searchQuery.isEmpty
    }

    var query: String {
        app.switcherCoordinator.searchQuery
    }

    func append(_ text: String) {
        guard !text.isEmpty,
              query.count < Self.maximumQueryLength else {
            return
        }

        if !isActive {
            app.switcherCoordinator.inputSelectionController.rememberSelectedSwitcherIndexForCurrentCollection()
        }
        app.switcherCoordinator.searchQuery.append(contentsOf: text)
        refreshSelection()
    }

    func deleteLastCharacter() {
        guard isActive else {
            return
        }

        app.switcherCoordinator.searchQuery.removeLast()
        if isActive {
            refreshSelection()
        } else {
            restoreSelectionAfterSearch()
            renderSelection()
        }
    }

    func resetSwitcherSearch() {
        app.switcherCoordinator.searchQuery = ""
    }

    func results(for row: SwitcherCollectionRow) -> [SwitcherItem] {
        let orderedConfigurationIDs = app.switcherCoordinator.rows.compactMap { candidateRow in
            candidateRow.isEverywhereRow ? nil : candidateRow.configuration.id
        }
        let searchOnlyItems = app.switcherCoordinator.searchOnlyItems.map { item in
            var targetedItem = item
            targetedItem.searchTargetConfigurationID = SwitcherSearchOnlyWindowPlanner.targetConfigurationID(
                for: item.openWindowConfigurationIDs,
                currentConfigurationID: row.configuration.id,
                orderedConfigurationIDs: orderedConfigurationIDs
            )
            return targetedItem
        }
        let everywhereItems = app.switcherCoordinator.everywhereItems.map { item in
            var mirroredItem = item
            mirroredItem.collectionRole = .everywhereMirror
            return mirroredItem
        }
        let additionalItems = app.switcherCoordinator.optionsController.shouldSearchAllCollections ?
            SwitcherSearchEngine.additionalItems(
                from: app.switcherCoordinator.rows,
                excluding: row.configuration.id
            ) :
            []
        return SwitcherSearchEngine.results(
            query: query,
            collectionItems: row.items,
            everywhereItems: everywhereItems,
            searchOnlyItems: searchOnlyItems,
            additionalItems: additionalItems
        )
    }

    func rebaseRemoteResultForActivation(_ item: SwitcherItem) -> Int? {
        let rows = app.switcherCoordinator.rows
        let currentIndex = app.switcherCoordinator.selectedCollectionIndex
        let targetIndex = SwitcherSearchEngine.activationCollectionIndex(
            for: item,
            rows: rows,
            fallback: currentIndex
        )
        guard targetIndex != currentIndex,
              rows.indices.contains(targetIndex) else {
            return nil
        }

        app.switcherCoordinator.selectedCollectionIndex = targetIndex
        app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
        guard let itemIndex = SwitcherSearchEngine.matchingItemIndex(
            for: item,
            in: app.switcherCoordinator.items
        ) else {
            app.switcherCoordinator.selectedCollectionIndex = currentIndex
            app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
            return nil
        }

        app.switcherCoordinator.selectedIndex = itemIndex
        return itemIndex
    }

    private func refreshSelection() {
        app.switcherCoordinator.selectedIndex = 0
        app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
        renderSelection()
    }

    private func restoreSelectionAfterSearch() {
        app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
        guard app.switcherCoordinator.rows.indices.contains(app.switcherCoordinator.selectedCollectionIndex) else {
            return
        }

        let row = app.switcherCoordinator.rows[app.switcherCoordinator.selectedCollectionIndex]
        let restoredIndex = app.switcherCoordinator.selectedIndexByCollectionID[row.configuration.id] ?? 0
        app.switcherCoordinator.selectedIndex = min(restoredIndex, max(app.switcherCoordinator.items.count - 1, 0))
    }

    private func renderSelection() {
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return
        }

        app.switcherCoordinator.renderingController.renderSwitcherItems()
        app.switcherCoordinator.renderingController.showSwitcherPanel()
    }
}
