import AppKit
import Foundation

extension AppCoordinator {
func installSwitcherKeyMonitor() {
    switcherSession.inputController.install(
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
            self?.hideWindowSwitcher(restoreFocus: false)
        },
        shouldIgnoreResignActive: { [weak self] in
            self?.isSwitcherPreviewActivation == true
        },
        cancelFromResignActive: { [weak self] in
            self?.hideWindowSwitcher(restoreFocus: false)
        }
    )
}

func recordSwitcherMouseMovement(_ event: NSEvent) {
    guard switcherPanel?.isVisible == true else {
        return
    }
    lastSwitcherMouseMovementTime = event.timestamp
}

var shouldHonorSwitcherHover: Bool {
    guard switcherPanel?.isVisible == true else {
        return false
    }
    return ProcessInfo.processInfo.systemUptime - lastSwitcherMouseMovementTime < 0.35
}

func resetSwitcherModifierStateFromCurrentFlags() {
    let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
    switcherSession.modifierStateMachine.reset(
        commandDown: flags.contains(.command),
        optionDown: flags.contains(.option)
    )
}

func handleSwitcherModifierFlags(_ event: NSEvent) {
    guard switcherPanel?.isVisible == true else {
        return
    }

    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    let commandDown = flags.contains(.command)
    let optionDown = flags.contains(.option)

    let actions = switcherSession.modifierStateMachine.actions(
        commandDown: commandDown,
        optionDown: optionDown,
        selectedRowIsEverywhere: selectedSwitcherRow()?.isEverywhereRow == true
    )
    if actions.contains(.selectEverywhereRow) {
        _ = selectEverywhereSwitcherRow()
    }
    if actions.contains(.returnFromEverywhereRow) {
        _ = returnToSwitcherCollectionRowFromEverywhere()
    }
}

func handleSwitcherKey(_ event: NSEvent) -> Bool {
    guard switcherPanel?.isVisible == true else {
        return false
    }

    if hotKeyCoordinator.currentWindowSwitcherShortcut.matches(event),
       ProcessInfo.processInfo.systemUptime < suppressSwitcherShortcutKeyUntil {
        return true
    }

    if let number = switcherNumberSelection(for: event) {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command),
           !selectEverywhereSwitcherRow(),
           selectedSwitcherRow()?.isEverywhereRow != true {
            return true
        }
        selectSwitcherItem(number: number)
        return true
    }

    switch event.keyCode {
    case 36, 76:
        activateSelectedSwitcherItem()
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
        hideWindowSwitcher(restoreFocus: true)
        return true
    default:
        return true
    }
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
    guard switcherPanel?.isVisible == true else {
        return
    }

    let dominantDelta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : -event.scrollingDeltaY
    guard dominantDelta != 0 else {
        return
    }

    selectSwitcherItem(offset: dominantDelta > 0 ? 1 : -1)
}

func selectSwitcherItem(offset: Int) {
    guard !switcherItems.isEmpty else {
        return
    }

    selectedSwitcherIndex = (selectedSwitcherIndex + offset + switcherItems.count) % switcherItems.count
    rememberSelectedSwitcherIndexForCurrentCollection()
    refreshSelectedSwitcherItems()
    renderSwitcherItems()
    previewSelectedSwitcherItem()
}

func selectSwitcherItem(index: Int) {
    guard switcherItems.indices.contains(index),
          selectedSwitcherIndex != index else {
        return
    }

    selectedSwitcherIndex = index
    rememberSelectedSwitcherIndexForCurrentCollection()
    refreshSelectedSwitcherItems()
    renderSwitcherItems()
    previewSelectedSwitcherItem()
}

func selectSwitcherItem(number: Int) {
    selectSwitcherItem(index: number - 1)
}

func selectSwitcherCollection(offset: Int) {
    let navigableIndices = switcherRows.indices.filter { !switcherRows[$0].isEverywhereRow }
    guard !navigableIndices.isEmpty else {
        return
    }

    let currentIndex = switcherRows.indices.contains(selectedSwitcherCollectionIndex) ?
        selectedSwitcherCollectionIndex :
        selectedConfigurationSwitcherRowIndex()
    let baseIndex = switcherRows[currentIndex].isEverywhereRow ?
        (validSwitcherReturnIndexFromEverywhere() ?? selectedConfigurationSwitcherRowIndex()) :
        currentIndex
    let currentPosition = navigableIndices.firstIndex(of: baseIndex) ?? 0
    let nextPosition = (currentPosition + offset + navigableIndices.count) % navigableIndices.count
    selectSwitcherCollection(at: navigableIndices[nextPosition])
}

func selectSwitcherCollection(at rowIndex: Int) {
    guard switcherRows.indices.contains(rowIndex) else {
        return
    }

    rememberSelectedSwitcherIndexForCurrentCollection()
    let previousSelectedIndex = selectedSwitcherIndex
    selectedSwitcherCollectionIndex = rowIndex
    if !switcherRows[rowIndex].isEverywhereRow {
        returnSwitcherCollectionIndexBeforeEverywhere = nil
    }
    selectedSwitcherIndex = restoredSwitcherIndex(
        forCollectionAt: selectedSwitcherCollectionIndex,
        fallback: previousSelectedIndex
    )
    refreshSelectedSwitcherItems()
    if shouldApplySwitcherCollectionWhileBrowsing {
        _ = applySwitcherCollectionIfNeeded(at: selectedSwitcherCollectionIndex)
    }
    guard switcherPanel?.isVisible == true else {
        return
    }

    refreshSelectedSwitcherItems()
    renderSwitcherItems()
    showSwitcherPanel()
    refocusSwitcherPanel()
    previewSelectedSwitcherItem()
}

@discardableResult
func selectEverywhereSwitcherRow() -> Bool {
    guard let everywhereIndex = switcherRows.firstIndex(where: { $0.isEverywhereRow }) else {
        return false
    }

    if selectedSwitcherCollectionIndex != everywhereIndex {
        if switcherRows.indices.contains(selectedSwitcherCollectionIndex),
           !switcherRows[selectedSwitcherCollectionIndex].isEverywhereRow {
            returnSwitcherCollectionIndexBeforeEverywhere = selectedSwitcherCollectionIndex
        }
        selectSwitcherCollection(at: everywhereIndex)
    }
    return true
}

@discardableResult
func returnToSwitcherCollectionRowFromEverywhere() -> Bool {
    guard selectedSwitcherRow()?.isEverywhereRow == true else {
        return false
    }

    let targetIndex = validSwitcherReturnIndexFromEverywhere() ?? selectedConfigurationSwitcherRowIndex()
    guard switcherRows.indices.contains(targetIndex),
          !switcherRows[targetIndex].isEverywhereRow else {
        return false
    }

    selectSwitcherCollection(at: targetIndex)
    return true
}

func rememberSelectedSwitcherIndexForCurrentCollection() {
    guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
        return
    }
    let configurationID = switcherRows[selectedSwitcherCollectionIndex].configuration.id
    switcherSelectedIndexByCollectionID[configurationID] = selectedSwitcherIndex
}

func restoredSwitcherIndex(forCollectionAt collectionIndex: Int, fallback: Int) -> Int {
    guard switcherRows.indices.contains(collectionIndex) else {
        return 0
    }
    let row = switcherRows[collectionIndex]
    let restoredIndex = switcherSelectedIndexByCollectionID[row.configuration.id] ?? fallback
    return min(restoredIndex, max(row.items.count - 1, 0))
}

func refreshSelectedSwitcherItems() {
    guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
        switcherItems = []
        selectedSwitcherIndex = 0
        return
    }

    switcherItems = switcherRows[selectedSwitcherCollectionIndex].items
    if switcherItems.isEmpty {
        selectedSwitcherIndex = 0
    } else {
        selectedSwitcherIndex = min(selectedSwitcherIndex, switcherItems.count - 1)
    }
}

func selectedSwitcherItem() -> SwitcherItem? {
    guard switcherItems.indices.contains(selectedSwitcherIndex) else {
        return nil
    }
    return switcherItems[selectedSwitcherIndex]
}

var selectedSwitcherRowIsActiveCollection: Bool {
    guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
        return false
    }

    let row = switcherRows[selectedSwitcherCollectionIndex]
    guard !row.isEverywhereRow else {
        return false
    }
    return row.configuration.id == settings.selectedConfigurationID
}

func previewSelectedSwitcherItem() {
    guard isSwitcherAutoHighlightEnabled else {
        switcherPreviewedApplication = nil
        return
    }

    guard selectedSwitcherRowIsActiveCollection else {
        return
    }

    guard let selectedItem = selectedSwitcherItem(),
          let application = selectedItem.application else {
        return
    }
    guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
        return
    }

    if switcherPreviewedApplication?.processIdentifier == application.processIdentifier {
        return
    }

    let placementStatus = switcherPlacementStatus(
        for: application,
        configuration: switcherRows[selectedSwitcherCollectionIndex].configuration
    )
    guard !placementStatus.isMisplaced else {
        switcherPreviewedApplication = nil
        return
    }

    switcherPreviewedApplication = application
    isSwitcherPreviewActivation = true
    guard activateApplicationForSwitcher(application) else {
        isSwitcherPreviewActivation = false
        switcherPreviewedApplication = nil
        return
    }
    refocusSwitcherPanel()
    isSwitcherPreviewActivation = false
}
}
