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
        let additionalItems = app.switcherCoordinator.optionsController.shouldSearchAllCollections ?
            app.switcherCoordinator.rows
                .filter { candidateRow in
                    !candidateRow.isEverywhereRow &&
                        candidateRow.configuration.id != row.configuration.id
                }
                .flatMap(\.items) :
            []
        return SwitcherSearchEngine.results(
            query: query,
            collectionItems: row.items,
            everywhereItems: app.switcherCoordinator.everywhereItems,
            additionalItems: additionalItems
        )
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
        app.switcherCoordinator.inputSelectionController.previewSelectedSwitcherItem()
    }
}
