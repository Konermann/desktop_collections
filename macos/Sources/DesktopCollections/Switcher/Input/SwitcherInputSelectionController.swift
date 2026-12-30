import AppKit
import Foundation

final class SwitcherInputSelectionController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func installSwitcherKeyMonitor() {
        app.switcherCoordinator.inputController.install(
            handleKey: { [weak self] event in
                self?.handleSwitcherKey(event) == true
            },
            handleFlags: { [weak self] event in
                self?.handleSwitcherModifierFlags(event)
            },
            recordMouseMovement: { [weak self] event in
                self?.recordSwitcherMouseMovement(event)
            },
            takeFocus: { [weak self] in
                self?.app.switcherCoordinator.activationController.refocusSwitcherPanel()
            },
            cancel: { [weak self] in
                self?.app.switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: false)
            }
        )
    }

    func recordSwitcherMouseMovement(_ event: NSEvent) {
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return
        }
        let location = NSEvent.mouseLocation
        if let previousLocation = app.switcherCoordinator.lastMouseLocation {
            let distance = hypot(location.x - previousLocation.x, location.y - previousLocation.y)
            guard distance > 1.5 else {
                return
            }
        }
        app.switcherCoordinator.lastMouseLocation = location
        app.switcherCoordinator.lastMouseMovementTime = event.timestamp
    }

    var shouldHonorSwitcherHover: Bool {
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return false
        }
        return ProcessInfo.processInfo.systemUptime - app.switcherCoordinator.lastMouseMovementTime < 0.35
    }

    func resetSwitcherModifierStateFromCurrentFlags() {
        let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        app.switcherCoordinator.modifierStateMachine.reset(
            commandDown: flags.contains(.command),
            optionDown: flags.contains(.option)
        )
    }

    func handleSwitcherModifierFlags(_ event: NSEvent) {
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let commandDown = flags.contains(.command)
        let optionDown = flags.contains(.option)

        let actions = app.switcherCoordinator.modifierStateMachine.actions(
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
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return false
        }

        if app.hotKeyCoordinator.currentWindowSwitcherShortcut?.matches(event) == true,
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
            selectSwitcherItem(offset: 1)
            return true
        case 123:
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
        // Option may still be held after Option+Tab.
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !modifiers.contains(.command),
              !modifiers.contains(.control),
              let text = event.charactersIgnoringModifiers,
              !text.isEmpty else {
            return nil
        }
        if text == " " {
            return app.switcherCoordinator.searchController.isActive ? " " : nil
        }
        let allowed = CharacterSet.letters
            .union(.decimalDigits)
            .union(.nonBaseCharacters)
        guard text.unicodeScalars.allSatisfy(allowed.contains) else {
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
        guard app.switcherCoordinator.renderer.panel?.isVisible == true else {
            return
        }

        let phase = event.phase
        let shouldResetGesture = phase == .began || phase == .ended || phase == .cancelled
        let steps = app.switcherCoordinator.scrollAccumulator.stepCount(
            deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY,
            hasPreciseDeltas: event.hasPreciseScrollingDeltas,
            isMomentum: !event.momentumPhase.isEmpty,
            shouldResetGesture: shouldResetGesture
        )
        guard steps != 0 else {
            return
        }

        selectSwitcherItem(offset: steps)
    }

    func selectSwitcherItem(offset: Int) {
        let count = app.switcherCoordinator.items.count
        guard count > 0 else {
            return
        }

        let nextIndex = ((app.switcherCoordinator.selectedIndex + offset) % count + count) % count
        guard nextIndex != app.switcherCoordinator.selectedIndex else {
            return
        }
        app.switcherCoordinator.selectedIndex = nextIndex
        rememberSelectedSwitcherIndexForCurrentCollection()
        app.switcherCoordinator.renderingController.updateSelectedSwitcherItemHighlight()
    }

    func selectSwitcherItem(index: Int) {
        guard app.switcherCoordinator.items.indices.contains(index),
              app.switcherCoordinator.selectedIndex != index else {
            return
        }

        app.switcherCoordinator.selectedIndex = index
        rememberSelectedSwitcherIndexForCurrentCollection()
        app.switcherCoordinator.renderingController.updateSelectedSwitcherItemHighlight()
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

    /// The selected row and all to which one key leads: the collections above and below, and Quick Access.
    var rowsWithinOneKey: [Int] {
        let rows = app.switcherCoordinator.rows, selected = app.switcherCoordinator.selectedCollectionIndex
        guard rows.indices.contains(selected) else {
            return []
        }
        let collections = rows.indices.filter { !rows[$0].isEverywhereRow }
        let base = rows[selected].isEverywhereRow ?
            app.switcherCoordinator.renderingController.validSwitcherReturnIndexFromEverywhere() ??
                app.switcherCoordinator.renderingController.selectedConfigurationSwitcherRowIndex() :
            selected
        guard let position = collections.firstIndex(of: base) else {
            return [selected]
        }
        let around = [0, 1, collections.count - 1].map { collections[(position + $0) % collections.count] }
        var known: Set<Int> = []
        return (around + rows.indices.filter { rows[$0].isEverywhereRow }).filter { known.insert($0).inserted }
    }

    func selectSwitcherCollection(at rowIndex: Int) {
        guard app.switcherCoordinator.rows.indices.contains(rowIndex) else {
            return
        }

        select(rowAt: rowIndex)
        let isVisible = app.switcherCoordinator.renderer.panel?.isVisible == true
        if isVisible {
            app.switcherCoordinator.preparation.showNeighbor()
        }
        if app.switcherCoordinator.optionsController.shouldApplyCollectionWhileBrowsing,
           app.switcherCoordinator.activationController.applySwitcherCollectionIfNeeded(at: rowIndex) {
            app.switcherCoordinator.didApplyCollectionWhileBrowsing = true
            app.switcherCoordinator.inputController.desktopsWillChange()
        }
        guard isVisible else {
            return
        }

        app.switcherCoordinator.renderingController.renderSwitcherItems()
        app.switcherCoordinator.renderingController.showSwitcherPanel()
        app.switcherCoordinator.activationController.refocusSwitcherPanel()
    }

    /// Changes nothing but the selection. Quick Access remembers from which collection the user comes.
    func select(rowAt rowIndex: Int) {
        rememberSelectedSwitcherIndexForCurrentCollection()
        let previousSelectedIndex = app.switcherCoordinator.searchController.isActive ? 0 : app.switcherCoordinator.selectedIndex
        let previousRowIndex = app.switcherCoordinator.selectedCollectionIndex
        app.switcherCoordinator.selectedCollectionIndex = rowIndex
        if !app.switcherCoordinator.rows[rowIndex].isEverywhereRow {
            app.switcherCoordinator.returnCollectionIndexBeforeEverywhere = nil
        } else if app.switcherCoordinator.rows.indices.contains(previousRowIndex),
                  !app.switcherCoordinator.rows[previousRowIndex].isEverywhereRow {
            app.switcherCoordinator.returnCollectionIndexBeforeEverywhere = previousRowIndex
        }
        app.switcherCoordinator.selectedIndex = restoredSwitcherIndex(
            forCollectionAt: app.switcherCoordinator.selectedCollectionIndex,
            fallback: previousSelectedIndex
        )
        refreshSelectedSwitcherItems()
        if app.switcherCoordinator.searchController.isActive {
            app.switcherCoordinator.selectedIndex = 0
        }
    }

    @discardableResult
    func selectEverywhereSwitcherRow() -> Bool {
        guard let everywhereIndex = app.switcherCoordinator.rows.firstIndex(where: { $0.isEverywhereRow }) else {
            return false
        }

        if app.switcherCoordinator.selectedCollectionIndex != everywhereIndex {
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

    /// What the user can choose while this row is selected.
    func selectableItems(in row: SwitcherCollectionRow) -> [SwitcherItem] {
        app.switcherCoordinator.searchController.isActive ?
            app.switcherCoordinator.searchController.results(for: row) :
            row.items
    }

    func refreshSelectedSwitcherItems() {
        guard app.switcherCoordinator.rows.indices.contains(app.switcherCoordinator.selectedCollectionIndex) else {
            app.switcherCoordinator.items = []
            app.switcherCoordinator.selectedIndex = 0
            return
        }

        let row = app.switcherCoordinator.rows[app.switcherCoordinator.selectedCollectionIndex]
        app.switcherCoordinator.items = selectableItems(in: row)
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

}
