import AppKit
import Foundation

final class SwitcherInputSelectionController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func installSwitcherKeyMonitor() {
        app.switcherCoordinator.session.inputController.install(
            handleKey: { [weak self] event in
                self?.handleSwitcherKey(event) == true
            },
            handleFlags: { [weak self] event in
                self?.handleSwitcherModifierFlags(event)
            },
            recordMouseMovement: { [weak self] event in
                self?.recordSwitcherMouseMovement(event)
            },
            cancelFromOutsideClick: { [weak self] in
                self?.app.switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: false)
            },
            shouldIgnoreResignActive: { [weak self] in
                self?.app.switcherCoordinator.isPreviewActivation == true
            },
            cancelFromResignActive: { [weak self] in
                self?.app.switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: false)
            }
        )
    }

    func recordSwitcherMouseMovement(_ event: NSEvent) {
        guard app.switcherCoordinator.panel?.isVisible == true else {
            return
        }
        app.switcherCoordinator.lastMouseMovementTime = event.timestamp
    }

    var shouldHonorSwitcherHover: Bool {
        guard app.switcherCoordinator.panel?.isVisible == true else {
            return false
        }
        return ProcessInfo.processInfo.systemUptime - app.switcherCoordinator.lastMouseMovementTime < 0.35
    }

    func resetSwitcherModifierStateFromCurrentFlags() {
        let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        app.switcherCoordinator.session.modifierStateMachine.reset(
            commandDown: flags.contains(.command),
            optionDown: flags.contains(.option)
        )
    }

    func handleSwitcherModifierFlags(_ event: NSEvent) {
        guard app.switcherCoordinator.panel?.isVisible == true else {
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let commandDown = flags.contains(.command)
        let optionDown = flags.contains(.option)

        let actions = app.switcherCoordinator.session.modifierStateMachine.actions(
            commandDown: commandDown,
            optionDown: optionDown,
            selectedRowIsEverywhere: app.switcherCoordinator.renderingController.selectedSwitcherRow()?.isEverywhereRow == true
        )
        if actions.contains(.selectEverywhereRow) {
            _ = selectEverywhereSwitcherRow()
        }
        if actions.contains(.returnFromEverywhereRow) {
            _ = returnToSwitcherCollectionRowFromEverywhere()
        }
    }

    func handleSwitcherKey(_ event: NSEvent) -> Bool {
        guard app.switcherCoordinator.panel?.isVisible == true else {
            return false
        }

        if app.hotKeyCoordinator.currentWindowSwitcherShortcut.matches(event),
           ProcessInfo.processInfo.systemUptime < app.switcherCoordinator.suppressShortcutKeyUntil {
            return true
        }

        if let number = switcherNumberSelection(for: event) {
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command),
               !selectEverywhereSwitcherRow(),
               app.switcherCoordinator.renderingController.selectedSwitcherRow()?.isEverywhereRow != true {
                return true
            }
            selectSwitcherItem(number: number)
            return true
        }

        if event.keyCode == 51 {
            app.switcherCoordinator.searchController.deleteLastCharacter()
            return true
        }

        switch event.keyCode {
        case 36, 76:
            app.switcherCoordinator.activationController.activateSelectedSwitcherItem()
            return true
        case 48:
            selectSwitcherItem(offset: event.modifierFlags.contains(.shift) ? -1 : 1)
            return true
        case 124:
            app.switcherCoordinator.searchController.cancelBeforeHorizontalNavigation()
            selectSwitcherItem(offset: 1)
            return true
        case 123:
            app.switcherCoordinator.searchController.cancelBeforeHorizontalNavigation()
            selectSwitcherItem(offset: -1)
            return true
        case 125:
            selectSwitcherCollection(offset: 1)
            return true
        case 126:
            selectSwitcherCollection(offset: -1)
            return true
        case 53:
            app.switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: true)
            return true
        default:
            if let text = switcherSearchText(for: event) {
                app.switcherCoordinator.searchController.append(text)
            }
            return true
        }
    }

    func switcherSearchText(for event: NSEvent) -> String? {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !modifiers.contains(.command),
              !modifiers.contains(.control),
              let text = event.charactersIgnoringModifiers,
              !text.isEmpty,
              text.unicodeScalars.allSatisfy(CharacterSet.letters.contains) else {
            return nil
        }
        return text
    }

    func switcherNumberSelection(for event: NSEvent) -> Int? {
        switch event.keyCode {
        case 18, 83:
            return 1
        case 19, 84:
            return 2
        case 20, 85:
            return 3
        case 21, 86:
            return 4
        case 23, 87:
            return 5
        case 22, 88:
            return 6
        case 26, 89:
            return 7
        case 28, 91:
            return 8
        case 25, 92:
            return 9
        case 29, 82:
            return 10
        default:
            return nil
        }
    }

    func handleSwitcherScroll(_ event: NSEvent) {
        guard app.switcherCoordinator.panel?.isVisible == true else {
            return
        }

        let dominantDelta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ?
            event.scrollingDeltaX :
            -event.scrollingDeltaY
        guard dominantDelta != 0 else {
            return
        }

        selectSwitcherItem(offset: dominantDelta > 0 ? 1 : -1)
    }

    func selectSwitcherItem(offset: Int) {
        guard !app.switcherCoordinator.items.isEmpty else {
            return
        }

        app.switcherCoordinator.selectedIndex = (app.switcherCoordinator.selectedIndex + offset + app.switcherCoordinator.items.count) % app.switcherCoordinator.items.count
        rememberSelectedSwitcherIndexForCurrentCollection()
        refreshSelectedSwitcherItems()
        app.switcherCoordinator.renderingController.renderSwitcherItems()
        previewSelectedSwitcherItem()
    }

    func selectSwitcherItem(index: Int) {
        guard app.switcherCoordinator.items.indices.contains(index),
              app.switcherCoordinator.selectedIndex != index else {
            return
        }

        app.switcherCoordinator.selectedIndex = index
        rememberSelectedSwitcherIndexForCurrentCollection()
        refreshSelectedSwitcherItems()
        app.switcherCoordinator.renderingController.renderSwitcherItems()
        previewSelectedSwitcherItem()
    }

    func selectSwitcherItem(number: Int) {
        selectSwitcherItem(index: number - 1)
    }

    func selectSwitcherCollection(offset: Int) {
        let navigableIndices = app.switcherCoordinator.rows.indices.filter { !app.switcherCoordinator.rows[$0].isEverywhereRow }
        guard !navigableIndices.isEmpty else {
            return
        }

        let currentIndex = app.switcherCoordinator.rows.indices.contains(app.switcherCoordinator.selectedCollectionIndex) ?
            app.switcherCoordinator.selectedCollectionIndex :
            app.switcherCoordinator.renderingController.selectedConfigurationSwitcherRowIndex()
        let baseIndex = app.switcherCoordinator.rows[currentIndex].isEverywhereRow ?
            (app.switcherCoordinator.renderingController.validSwitcherReturnIndexFromEverywhere() ??
                app.switcherCoordinator.renderingController.selectedConfigurationSwitcherRowIndex()) :
            currentIndex
        let currentPosition = navigableIndices.firstIndex(of: baseIndex) ?? 0
        let nextPosition = (currentPosition + offset + navigableIndices.count) % navigableIndices.count
        selectSwitcherCollection(at: navigableIndices[nextPosition])
    }

    func selectSwitcherCollection(at rowIndex: Int) {
        guard app.switcherCoordinator.rows.indices.contains(rowIndex) else {
            return
        }

        rememberSelectedSwitcherIndexForCurrentCollection()
        let previousSelectedIndex = app.switcherCoordinator.searchController.isActive ? 0 : app.switcherCoordinator.selectedIndex
        app.switcherCoordinator.selectedCollectionIndex = rowIndex
        if !app.switcherCoordinator.rows[rowIndex].isEverywhereRow {
            app.switcherCoordinator.returnCollectionIndexBeforeEverywhere = nil
        }
        app.switcherCoordinator.selectedIndex = restoredSwitcherIndex(
            forCollectionAt: app.switcherCoordinator.selectedCollectionIndex,
            fallback: previousSelectedIndex
        )
        refreshSelectedSwitcherItems()
        if app.switcherCoordinator.searchController.isActive {
            app.switcherCoordinator.selectedIndex = 0
        }
        if app.switcherCoordinator.optionsController.shouldApplyCollectionWhileBrowsing {
            _ = app.switcherCoordinator.activationController.applySwitcherCollectionIfNeeded(at: app.switcherCoordinator.selectedCollectionIndex)
        }
        guard app.switcherCoordinator.panel?.isVisible == true else {
            return
        }

        refreshSelectedSwitcherItems()
        app.switcherCoordinator.renderingController.renderSwitcherItems()
        app.switcherCoordinator.renderingController.showSwitcherPanel()
        app.switcherCoordinator.activationController.refocusSwitcherPanel()
        previewSelectedSwitcherItem()
    }

    @discardableResult
    func selectEverywhereSwitcherRow() -> Bool {
        guard let everywhereIndex = app.switcherCoordinator.rows.firstIndex(where: { $0.isEverywhereRow }) else {
            return false
        }

        if app.switcherCoordinator.selectedCollectionIndex != everywhereIndex {
            if app.switcherCoordinator.rows.indices.contains(app.switcherCoordinator.selectedCollectionIndex),
               !app.switcherCoordinator.rows[app.switcherCoordinator.selectedCollectionIndex].isEverywhereRow {
                app.switcherCoordinator.returnCollectionIndexBeforeEverywhere = app.switcherCoordinator.selectedCollectionIndex
            }
            selectSwitcherCollection(at: everywhereIndex)
        }
        return true
    }

    @discardableResult
    func returnToSwitcherCollectionRowFromEverywhere() -> Bool {
        guard app.switcherCoordinator.renderingController.selectedSwitcherRow()?.isEverywhereRow == true else {
            return false
        }

        let targetIndex = app.switcherCoordinator.renderingController.validSwitcherReturnIndexFromEverywhere() ??
            app.switcherCoordinator.renderingController.selectedConfigurationSwitcherRowIndex()
        guard app.switcherCoordinator.rows.indices.contains(targetIndex),
              !app.switcherCoordinator.rows[targetIndex].isEverywhereRow else {
            return false
        }

        selectSwitcherCollection(at: targetIndex)
        return true
    }

    func rememberSelectedSwitcherIndexForCurrentCollection() {
        guard !app.switcherCoordinator.searchController.isActive else {
            return
        }
        guard app.switcherCoordinator.rows.indices.contains(app.switcherCoordinator.selectedCollectionIndex) else {
            return
        }
        let configurationID = app.switcherCoordinator.rows[app.switcherCoordinator.selectedCollectionIndex].configuration.id
        app.switcherCoordinator.selectedIndexByCollectionID[configurationID] = app.switcherCoordinator.selectedIndex
    }

    func restoredSwitcherIndex(forCollectionAt collectionIndex: Int, fallback: Int) -> Int {
        guard app.switcherCoordinator.rows.indices.contains(collectionIndex) else {
            return 0
        }
        let row = app.switcherCoordinator.rows[collectionIndex]
        let restoredIndex = app.switcherCoordinator.selectedIndexByCollectionID[row.configuration.id] ?? fallback
        return min(restoredIndex, max(row.items.count - 1, 0))
    }

    func refreshSelectedSwitcherItems() {
        guard app.switcherCoordinator.rows.indices.contains(app.switcherCoordinator.selectedCollectionIndex) else {
            app.switcherCoordinator.items = []
            app.switcherCoordinator.selectedIndex = 0
            return
        }

        let row = app.switcherCoordinator.rows[app.switcherCoordinator.selectedCollectionIndex]
        app.switcherCoordinator.items = app.switcherCoordinator.searchController.isActive ?
            app.switcherCoordinator.searchController.results(for: row) :
            row.items
        if app.switcherCoordinator.items.isEmpty {
            app.switcherCoordinator.selectedIndex = 0
        } else {
            app.switcherCoordinator.selectedIndex = min(app.switcherCoordinator.selectedIndex, app.switcherCoordinator.items.count - 1)
        }
    }

    func selectedSwitcherItem() -> SwitcherItem? {
        guard app.switcherCoordinator.items.indices.contains(app.switcherCoordinator.selectedIndex) else {
            return nil
        }
        return app.switcherCoordinator.items[app.switcherCoordinator.selectedIndex]
    }

    var selectedSwitcherRowIsActiveCollection: Bool {
        guard app.switcherCoordinator.rows.indices.contains(app.switcherCoordinator.selectedCollectionIndex) else {
            return false
        }

        let row = app.switcherCoordinator.rows[app.switcherCoordinator.selectedCollectionIndex]
        guard !row.isEverywhereRow else {
            return false
        }
        return row.configuration.id == app.settings.selectedConfigurationID
    }

    func previewSelectedSwitcherItem() {
        guard app.switcherCoordinator.optionsController.isAutoHighlightEnabled else {
            app.switcherCoordinator.previewedApplication = nil
            return
        }

        guard selectedSwitcherRowIsActiveCollection else {
            return
        }

        guard let selectedItem = selectedSwitcherItem(),
              let application = selectedItem.application else {
            return
        }
        guard app.switcherCoordinator.rows.indices.contains(app.switcherCoordinator.selectedCollectionIndex) else {
            return
        }

        if app.switcherCoordinator.previewedApplication?.processIdentifier == application.processIdentifier {
            return
        }

        let placementStatus = app.switcherCoordinator.placementController.switcherPlacementStatus(
            for: application,
            configuration: app.switcherCoordinator.rows[app.switcherCoordinator.selectedCollectionIndex].configuration
        )
        guard !placementStatus.isMisplaced else {
            app.switcherCoordinator.previewedApplication = nil
            return
        }

        app.switcherCoordinator.previewedApplication = application
        app.switcherCoordinator.isPreviewActivation = true
        if app.switcherCoordinator.appOrderSnapshot.isEmpty {
            app.switcherCoordinator.stateController.captureSwitcherAppOrderSnapshot()
        }
        guard app.switcherCoordinator.activationController.activateApplicationForSwitcher(application) else {
            app.switcherCoordinator.isPreviewActivation = false
            app.switcherCoordinator.previewedApplication = nil
            return
        }
        app.switcherCoordinator.didPreviewApplication = true
        app.switcherCoordinator.activationController.refocusSwitcherPanel()
        app.switcherCoordinator.isPreviewActivation = false
    }
}
