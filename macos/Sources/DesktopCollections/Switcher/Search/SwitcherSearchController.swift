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
        let here = app.switcherCoordinator.collectionID(of: row)
        let searchOnlyItems = app.switcherCoordinator.searchOnlyItems.map { targeted($0, from: here) }
        let unsortedItems = app.switcherCoordinator.rows.unsortedItems.map { targeted($0, from: here) }
        let everywhereItems = app.switcherCoordinator.everywhereItems.map { item in
            var mirroredItem = item
            mirroredItem.collectionRole = .everywhereMirror
            return mirroredItem
        }
        // Quick Access and the apps without a place are no collections, so the one on the screen is searched as well.
        let current = app.switcherCoordinator.rows.filter { $0.configuration.id == here }
        let others = app.switcherCoordinator.rows.filter { $0.configuration.id != here }
        let additionalItems = SwitcherSearchEngine.additionalItems(
            from: app.switcherCoordinator.optionsController.shouldSearchAllCollections ? current + others : current,
            excluding: row.configuration.id
        )
        return SwitcherSearchEngine.results(
            query: query,
            collectionItems: row.items,
            everywhereItems: everywhereItems,
            searchOnlyItems: searchOnlyItems,
            unsortedItems: unsortedItems,
            additionalItems: additionalItems
        )
    }

    /// An app that belongs to no collection leads to the one with its window, unless there is one here.
    private func targeted(_ item: SwitcherItem, from here: UUID) -> SwitcherItem {
        var targetedItem = item
        let opensWindowHere = item.collectionRole == .unsorted &&
            app.collectionWindowController.usesWindowPerCollectionBehavior(item)
        targetedItem.searchTargetConfigurationID = opensWindowHere ? nil :
            SwitcherSearchOnlyWindowPlanner.targetConfigurationID(
                for: item.openWindowConfigurationIDs,
                currentConfigurationID: here,
                orderedConfigurationIDs: app.switcherCoordinator.rows.filter(\.isCollection).map(\.configuration.id)
            )
        return targetedItem
    }

    func rebaseRemoteResultForActivation(_ item: SwitcherItem) -> Int? {
        let rows = app.switcherCoordinator.rows
        let currentIndex = app.switcherCoordinator.selectedCollectionIndex
        let item = item.collectionRole == .unsorted && rows.indices.contains(currentIndex) ?
            targeted(item, from: app.switcherCoordinator.collectionID(of: rows[currentIndex])) :
            item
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
