import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
@objc func showSpaceSets(_ sender: Any?) {
    showSpaceSetsWindow()
}

@objc func closeSpaceSetsWindow(_ sender: Any?) {
    if switcherPanel?.isVisible == true {
        hideWindowSwitcher(restoreFocus: true)
        return
    }

    window?.performClose(sender)
}

@objc func openWindowSwitcher(_ sender: Any?) {
    showOrAdvanceWindowSwitcher()
}

func toggleSpaceSetsWindow() {
    if let window,
       window.isVisible && NSApp.isActive {
        window.orderOut(nil)
    } else {
        showSpaceSetsWindow()
    }
}

func showSpaceSetsWindow() {
    if window == nil {
        buildWindow()
        refreshAll()
    }

    if !window.isVisible {
        window.center()
    }
    refreshSwitcherBlocklistControls()
    refreshSwitcherAssignmentControls()
    calculateInitialSettingsWindowSizeIfNeeded()
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    scheduleSettingsTabLayout()
    DispatchQueue.main.async { [weak self] in
        self?.repairSettingsTabLayout(reason: "window shown")
    }
    spacesetsDebugLog("show SpaceSets window selectedTab=\(settingsTabView?.selectedTabViewItem?.label ?? "<none>")", category: "Window")
}

func showOrAdvanceWindowSwitcher() {
    if switcherPanel?.isVisible == true {
        selectSwitcherItem(offset: 1)
        return
    }

    captureSwitcherPreviousApplication()
    captureSwitcherAppOrderSnapshot()
    switcherSelectedIndexByCollectionID.removeAll()
    invalidateSwitcherPlacementStatusCache()
    switcherRows = availableSwitcherCollectionRows()
    guard switcherRows.contains(where: { !$0.applications.isEmpty }) else {
        switcherPreviousApplication = nil
        switcherAppOrderSnapshot.removeAll()
        setStatus("No unblocked running apps are available for the switcher.", isError: true)
        return
    }

    selectedSwitcherCollectionIndex = selectedConfigurationIndex ?? 0
    selectedSwitcherIndex = 0
    refreshSelectedSwitcherItems()
    lastSwitcherMouseMovementTime = 0
    buildSwitcherPanelIfNeeded()
    renderSwitcherItems()
    showSwitcherPanel()
    installSwitcherKeyMonitor()
    previewSelectedSwitcherItem()
}

}
