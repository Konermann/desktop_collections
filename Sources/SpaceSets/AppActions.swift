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
    let profiler = SpaceSetsProfiler(
        "WindowSwitcher.open",
        metadata: "alreadyVisible=\(switcherPanel?.isVisible == true)"
    )
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    if switcherPanel?.isVisible == true {
        profiler.measure("advance_selection") {
            selectSwitcherItem(offset: 1)
        }
        profileResult = "result=advanced"
        return
    }

    profiler.measure("capture_previous_application") {
        captureSwitcherPreviousApplication()
    }
    profiler.measure("capture_app_order_snapshot") {
        captureSwitcherAppOrderSnapshot()
    }
    profiler.measure("reset_switcher_state") {
        switcherSelectedIndexByCollectionID.removeAll()
    }
    switcherRows = profiler.measure("load_collection_rows") {
        availableSwitcherCollectionRows()
    }
    let rowCount = switcherRows.count
    let appCount = switcherRows.reduce(0) { $0 + $1.applications.count }
    guard switcherRows.contains(where: { !$0.applications.isEmpty }) else {
        switcherPreviousApplication = nil
        switcherAppOrderSnapshot.removeAll()
        setStatus("No unblocked running apps are available for the switcher.", isError: true)
        profileResult = "result=no_apps rows=\(rowCount) apps=\(appCount)"
        return
    }

    profiler.measure("select_initial_items", metadata: "rows=\(rowCount) apps=\(appCount)") {
        selectedSwitcherCollectionIndex = selectedConfigurationIndex ?? 0
        selectedSwitcherIndex = 0
        refreshSelectedSwitcherItems()
        lastSwitcherMouseMovementTime = 0
    }
    profiler.measure("build_panel_if_needed") {
        buildSwitcherPanelIfNeeded()
    }
    profiler.measure("render_items") {
        shouldDeferMissingSwitcherPlacementStatus = true
        renderSwitcherItems()
        shouldDeferMissingSwitcherPlacementStatus = false
    }
    profiler.measure("show_panel") {
        showSwitcherPanel()
    }
    profiler.measure("install_input_monitors") {
        installSwitcherKeyMonitor()
    }
    scheduleSwitcherPlacementStatusRefresh()
    profiler.measure("preview_selected_item") {
        previewSelectedSwitcherItem()
    }
    profileResult = "result=shown rows=\(rowCount) apps=\(appCount) selectedCollectionIndex=\(selectedSwitcherCollectionIndex) selectedItemIndex=\(selectedSwitcherIndex)"
}

}
