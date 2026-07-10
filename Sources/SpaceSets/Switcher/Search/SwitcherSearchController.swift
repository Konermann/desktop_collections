import AppKit
import Foundation

final class SwitcherSearchController {
    private static let maximumQueryLength = 32
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    var isActive: Bool {
        !app.switcherCoordinator.session.searchQuery.isEmpty
    }

    var query: String {
        app.switcherCoordinator.session.searchQuery
    }

    func append(_ text: String) {
        guard !text.isEmpty,
              query.count < Self.maximumQueryLength else {
            return
        }

        if !isActive {
            app.switcherCoordinator.inputSelectionController.rememberSelectedSwitcherIndexForCurrentCollection()
        }
        app.switcherCoordinator.session.searchQuery.append(contentsOf: text)
        refreshSelection()
    }

    func deleteLastCharacter() {
        guard isActive else {
            return
        }

        app.switcherCoordinator.session.searchQuery.removeLast()
        if isActive {
            refreshSelection()
        } else {
            restoreSelectionAfterSearch()
            renderSelection()
        }
    }

    func cancelBeforeHorizontalNavigation() {
        guard isActive else {
            return
        }

        app.switcherCoordinator.session.searchQuery = ""
        restoreSelectionAfterSearch()
    }

    func resetSwitcherSearch() {
        app.switcherCoordinator.session.searchQuery = ""
    }

    func results(for row: SwitcherCollectionRow) -> [SwitcherItem] {
        SwitcherSearchEngine.results(
            query: query,
            collectionItems: row.items,
            everywhereItems: app.switcherCoordinator.session.everywhereItems
        )
    }

    private func refreshSelection() {
        app.switcherCoordinator.selectedIndex = 0
        app.switcherCoordinator.inputSelectionController.refreshSelectedSwitcherItems()
        renderSelection()
        spacesetsDebugLog(
            "switcher search query=\(query.debugDescription) matches=\(app.switcherCoordinator.items.count)",
            category: "Switcher"
        )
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
        guard app.switcherCoordinator.panel?.isVisible == true else {
            return
        }

        app.switcherCoordinator.renderingController.renderSwitcherItems()
        app.switcherCoordinator.renderingController.showSwitcherPanel()
        app.switcherCoordinator.inputSelectionController.previewSelectedSwitcherItem()
    }
}
