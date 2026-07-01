import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement
import SwiftUI

extension AppCoordinator {
func buildWindow() {
    let profiler = SpaceSetsProfiler("SettingsWindow.buildWindow")
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )
    window.title = "SpaceSets"
    window.minSize = NSSize(width: 900, height: 620)
    window.isReleasedWhenClosed = false
    window.center()

    settingsUI.settingsWindowController.reset(to: .collections)
    settingsUI.settingsWindowController.onSelectionChanged = { [weak self] tab in
        self?.handleSettingsTabSelection(tab)
    }
    profiler.measure("build_tab_cache") {
        for tab in SettingsTab.allCases {
            _ = ensureSettingsTabContent(for: tab)
        }
    }

    let rootView = SpaceSetsSettingsRootView(
        model: settingsUI.settingsWindowController.model,
        contentProvider: self
    )
    let hostingView = NSHostingView(rootView: rootView)
    hostingView.translatesAutoresizingMaskIntoConstraints = false
    window.contentView = hostingView

    profiler.measure("install_mouse_monitor") {
        installSettingsWindowMouseMonitor()
    }
    profiler.measure("order_out") {
        window.orderOut(nil)
    }
    profileResult = "result=ok tabs=\(SettingsTab.allCases.count)"
}

func installSettingsWindowMouseMonitor() {
    if let settingsWindowMouseMonitor = settingsUI.settingsWindowMouseMonitor {
        NSEvent.removeMonitor(settingsWindowMouseMonitor)
        self.settingsUI.settingsWindowMouseMonitor = nil
    }

    settingsUI.settingsWindowMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
        guard let self,
              self.window != nil,
              event.window === self.window else {
            return event
        }

        return self.routeSettingsWindowMouseDown(event) ? nil : event
    }
}

func routeSettingsWindowMouseDown(_ event: NSEvent) -> Bool {
    if routeSwitcherAssignmentClick(event) {
        return true
    }

    if routeCollectionNameClick(event) {
        return true
    }

    return false
}

func routeSwitcherAssignmentClick(_ event: NSEvent) -> Bool {
    guard selectedSettingsTab() == .appSwitcher,
          settingsUI.appSwitcher.assignmentCandidateGrid != nil,
          settingsUI.appSwitcher.assignmentCandidateGrid.window === event.window else {
        return false
    }

    let point = settingsUI.appSwitcher.assignmentCandidateGrid.convert(event.locationInWindow, from: nil)
    guard settingsUI.appSwitcher.assignmentCandidateGrid.bounds.contains(point) else {
        return false
    }

    spacesetsDebugLog(
        "window router forwarding app-grid click point=\(NSStringFromPoint(point)) windowPoint=\(NSStringFromPoint(event.locationInWindow))",
        category: "MouseRouter"
    )
    return settingsUI.appSwitcher.assignmentCandidateGrid.handleMouseDown(at: point, source: "window-router")
}

func routeCollectionNameClick(_ event: NSEvent) -> Bool {
    guard selectedSettingsTab() == .collections,
          settingsUI.collections.tableView != nil,
          settingsUI.collections.tableView.window === event.window else {
        return false
    }

    let point = settingsUI.collections.tableView.convert(event.locationInWindow, from: nil)
    guard settingsUI.collections.tableView.bounds.contains(point) else {
        return false
    }

    let row = settingsUI.collections.tableView.row(at: point)
    let column = settingsUI.collections.tableView.column(at: point)
    guard row >= 0,
          column >= 0,
          settingsUI.collections.tableView.tableColumns.indices.contains(column),
          settingsUI.collections.tableView.tableColumns[column].identifier == Self.collectionNameColumnID else {
        return false
    }

    spacesetsDebugLog(
        "window router collection-name click row=\(row) column=\(column) point=\(NSStringFromPoint(point)) clickCount=\(event.clickCount)",
        category: "MouseRouter"
    )
    editCollectionName(at: row)
    return true
}

func settingsContentView(for tab: SettingsTab) -> NSView {
    ensureSettingsTabContent(for: tab)
}

func ensureSettingsTabContent(for tab: SettingsTab) -> NSView {
    settingsUI.settingsWindowController.contentView(for: tab) {
        SpaceSetsProfiler.measure(
            "SettingsWindow.buildTab",
            thresholdMs: 5,
            metadata: "tab=\(tab.rawValue)"
        ) {
            makeSettingsTabContent(for: tab)
        }
    }
}

func selectedSettingsTab() -> SettingsTab? {
    settingsUI.settingsWindowController.selectedTab
}

func isSelectedSettingsTab(_ tab: SettingsTab) -> Bool {
    selectedSettingsTab() == tab
}

func refreshSelectedSettingsTabControls() {
    guard let selectedTab = selectedSettingsTab() else {
        return
    }
    _ = ensureSettingsTabContent(for: selectedTab)

    let profiler = SpaceSetsProfiler(
        "SettingsWindow.refreshSelectedTabControls",
        metadata: "tab=\(selectedTab.rawValue)"
    )
    var profileResult = "result=unknown"
    defer {
        profiler.end(profileResult)
    }

    switch selectedTab {
    case .collections:
        profiler.measure("refresh_collections") {
            refreshCollectionsTabControls()
        }
    case .shortcuts:
        profiler.measure("refresh_shortcuts") {
            refreshShortcutFields()
        }
    case .appSwitcher:
        profiler.measure("refresh_switcher_toggles") {
            refreshSwitcherAutoHighlightControl()
            refreshSwitcherCollectionBrowsingControl()
            refreshSwitcherViewerSharedAppsControl()
            refreshSwitcherReopenWithoutWindowsControl()
        }
        profiler.measure("refresh_blocklist") {
            refreshSwitcherBlocklistControls()
        }
        profiler.measure("refresh_assignment") {
            refreshSwitcherAssignmentControls()
        }
    case .settings:
        profiler.measure("refresh_settings") {
            systemController.refreshStartAtLoginMenuItem()
            refreshSwitcherViewerSharedAppsControl()
            refreshSwitcherReopenWithoutWindowsControl()
        }
    case .spaces:
        break
    }
    profileResult = "result=ok tab=\(selectedTab.rawValue)"
}

func handleSettingsTabSelection(_ selectedTab: SettingsTab) {
    guard !settingsUI.isCalculatingSettingsWindowSize else {
        return
    }

    _ = ensureSettingsTabContent(for: selectedTab)
    spacesetsDebugLog("selected settings tab \(selectedTab.title)", category: "Window")
    scheduleSettingsTabLayout()
    if selectedTab == .appSwitcher {
        DispatchQueue.main.async { [weak self] in
            self?.refreshSelectedSettingsTabControls()
            self?.settingsUI.appSwitcher.assignmentCandidateGrid?.layoutSubtreeIfNeeded()
            self?.settingsUI.appSwitcher.assignmentCandidateGrid?.needsDisplay = true
            self?.repairSettingsTabLayout(reason: "app switcher selected")
            self?.spacesetsLogAppSwitcherLayout(reason: "tab selected")
        }
    }
}

func scheduleSettingsTabLayout() {
    guard !settingsUI.isSettingsTabLayoutScheduled else {
        return
    }

    settingsUI.isSettingsTabLayoutScheduled = true
    DispatchQueue.main.async { [weak self] in
        guard let self else {
            return
        }
        self.repairSettingsTabLayout(reason: "scheduled")
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }
            self.repairSettingsTabLayout(reason: "scheduled second pass")
            self.settingsUI.isSettingsTabLayoutScheduled = false
        }
    }
}
}
