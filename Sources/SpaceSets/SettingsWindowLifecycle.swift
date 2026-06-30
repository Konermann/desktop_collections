import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement
import SwiftUI

extension AppDelegate {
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

    settingsWindowController.reset(to: .collections)
    settingsWindowController.onSelectionChanged = { [weak self] tab in
        self?.handleSettingsTabSelection(tab)
    }
    profiler.measure("build_tab_cache") {
        for tab in SettingsTab.allCases {
            _ = ensureSettingsTabContent(for: tab)
        }
    }

    let rootView = SpaceSetsSettingsRootView(
        model: settingsWindowController.model,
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
    if let settingsWindowMouseMonitor {
        NSEvent.removeMonitor(settingsWindowMouseMonitor)
        self.settingsWindowMouseMonitor = nil
    }

    settingsWindowMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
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
          switcherAssignmentCandidateGrid != nil,
          switcherAssignmentCandidateGrid.window === event.window else {
        return false
    }

    let point = switcherAssignmentCandidateGrid.convert(event.locationInWindow, from: nil)
    guard switcherAssignmentCandidateGrid.bounds.contains(point) else {
        return false
    }

    spacesetsDebugLog(
        "window router forwarding app-grid click point=\(NSStringFromPoint(point)) windowPoint=\(NSStringFromPoint(event.locationInWindow))",
        category: "MouseRouter"
    )
    return switcherAssignmentCandidateGrid.handleMouseDown(at: point, source: "window-router")
}

func routeCollectionNameClick(_ event: NSEvent) -> Bool {
    guard selectedSettingsTab() == .collections,
          collectionTableView != nil,
          collectionTableView.window === event.window else {
        return false
    }

    let point = collectionTableView.convert(event.locationInWindow, from: nil)
    guard collectionTableView.bounds.contains(point) else {
        return false
    }

    let row = collectionTableView.row(at: point)
    let column = collectionTableView.column(at: point)
    guard row >= 0,
          column >= 0,
          collectionTableView.tableColumns.indices.contains(column),
          collectionTableView.tableColumns[column].identifier == Self.collectionNameColumnID else {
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
    settingsWindowController.contentView(for: tab) {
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
    settingsWindowController.selectedTab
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
            refreshStartAtLoginMenuItem()
            refreshSwitcherViewerSharedAppsControl()
            refreshSwitcherReopenWithoutWindowsControl()
        }
    case .spaces:
        break
    }
    profileResult = "result=ok tab=\(selectedTab.rawValue)"
}

func handleSettingsTabSelection(_ selectedTab: SettingsTab) {
    guard !isCalculatingSettingsWindowSize else {
        return
    }

    _ = ensureSettingsTabContent(for: selectedTab)
    spacesetsDebugLog("selected settings tab \(selectedTab.title)", category: "Window")
    scheduleSettingsTabLayout()
    if selectedTab == .appSwitcher {
        DispatchQueue.main.async { [weak self] in
            self?.refreshSelectedSettingsTabControls()
            self?.switcherAssignmentCandidateGrid?.layoutSubtreeIfNeeded()
            self?.switcherAssignmentCandidateGrid?.needsDisplay = true
            self?.repairSettingsTabLayout(reason: "app switcher selected")
            self?.spacesetsLogAppSwitcherLayout(reason: "tab selected")
        }
    }
}

func scheduleSettingsTabLayout() {
    guard !isSettingsTabLayoutScheduled else {
        return
    }

    isSettingsTabLayoutScheduled = true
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
            self.isSettingsTabLayoutScheduled = false
        }
    }
}
}
