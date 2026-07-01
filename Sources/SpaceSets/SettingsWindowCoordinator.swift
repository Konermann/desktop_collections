import AppKit
import Foundation
import SwiftUI

final class SettingsWindowCoordinator: NSObject, SettingsTabContentProvider {
    private unowned let app: AppCoordinator
    lazy var layoutController = SettingsWindowLayoutController(app: app, coordinator: self)

    init(app: AppCoordinator) {
        self.app = app
    }

    func buildWindow() {
        let profiler = SpaceSetsProfiler("SettingsWindow.buildWindow")
        var profileResult = "result=unknown"
        defer {
            profiler.end(profileResult)
        }

        app.window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        app.window.title = "SpaceSets"
        app.window.minSize = NSSize(width: 900, height: 620)
        app.window.isReleasedWhenClosed = false
        app.window.center()

        app.settingsUI.settingsWindowController.reset(to: .collections)
        app.settingsUI.settingsWindowController.onSelectionChanged = { [weak self] tab in
            self?.handleSettingsTabSelection(tab)
        }
        profiler.measure("build_tab_cache") {
            for tab in SettingsTab.allCases {
                _ = ensureSettingsTabContent(for: tab)
            }
        }

        let rootView = SpaceSetsSettingsRootView(
            model: app.settingsUI.settingsWindowController.model,
            contentProvider: self
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        app.window.contentView = hostingView

        profiler.measure("install_mouse_monitor") {
            installSettingsWindowMouseMonitor()
        }
        profiler.measure("order_out") {
            app.window.orderOut(nil)
        }
        profileResult = "result=ok tabs=\(SettingsTab.allCases.count)"
    }

    func installSettingsWindowMouseMonitor() {
        if let settingsWindowMouseMonitor = app.settingsUI.settingsWindowMouseMonitor {
            NSEvent.removeMonitor(settingsWindowMouseMonitor)
            app.settingsUI.settingsWindowMouseMonitor = nil
        }

        app.settingsUI.settingsWindowMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            guard let self,
                  self.app.window != nil,
                  event.window === self.app.window else {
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
              app.settingsUI.appSwitcher.assignmentCandidateGrid != nil,
              app.settingsUI.appSwitcher.assignmentCandidateGrid.window === event.window else {
            return false
        }

        let point = app.settingsUI.appSwitcher.assignmentCandidateGrid.convert(event.locationInWindow, from: nil)
        guard app.settingsUI.appSwitcher.assignmentCandidateGrid.bounds.contains(point) else {
            return false
        }

        spacesetsDebugLog(
            "window router forwarding app-grid click point=\(NSStringFromPoint(point)) windowPoint=\(NSStringFromPoint(event.locationInWindow))",
            category: "MouseRouter"
        )
        return app.settingsUI.appSwitcher.assignmentCandidateGrid.handleMouseDown(at: point, source: "window-router")
    }

    func routeCollectionNameClick(_ event: NSEvent) -> Bool {
        guard selectedSettingsTab() == .collections,
              app.settingsUI.collections.tableView != nil,
              app.settingsUI.collections.tableView.window === event.window else {
            return false
        }

        let point = app.settingsUI.collections.tableView.convert(event.locationInWindow, from: nil)
        guard app.settingsUI.collections.tableView.bounds.contains(point) else {
            return false
        }

        let row = app.settingsUI.collections.tableView.row(at: point)
        let column = app.settingsUI.collections.tableView.column(at: point)
        guard row >= 0,
              column >= 0,
              app.settingsUI.collections.tableView.tableColumns.indices.contains(column),
              app.settingsUI.collections.tableView.tableColumns[column].identifier == AppCoordinator.collectionNameColumnID else {
            return false
        }

        spacesetsDebugLog(
            "window router collection-name click row=\(row) column=\(column) point=\(NSStringFromPoint(point)) clickCount=\(event.clickCount)",
            category: "MouseRouter"
        )
        app.collectionsController.editCollectionName(at: row)
        return true
    }

    func settingsContentView(for tab: SettingsTab) -> NSView {
        ensureSettingsTabContent(for: tab)
    }

    func ensureSettingsTabContent(for tab: SettingsTab) -> NSView {
        app.settingsUI.settingsWindowController.contentView(for: tab) {
            SpaceSetsProfiler.measure(
                "SettingsWindow.buildTab",
                thresholdMs: 5,
                metadata: "tab=\(tab.rawValue)"
            ) {
                makeSettingsTabContent(for: tab)
            }
        }
    }

    func makeSettingsTabContent(for tab: SettingsTab) -> NSView {
        switch tab {
        case .collections:
            return app.collectionsTabController.makeCollectionsTab()
        case .shortcuts:
            return app.shortcutSettingsController.makeShortcutsTab()
        case .appSwitcher:
            return app.switcherCoordinator.assignmentControlsController.makeAppSwitcherTab()
        case .settings:
            return app.systemController.makeSettingsTab()
        case .spaces:
            return app.spacesDiagnosticsController.makeSpacesTab()
        }
    }

    func selectedSettingsTab() -> SettingsTab? {
        app.settingsUI.settingsWindowController.selectedTab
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
                app.collectionsController.refreshCollectionsTabControls()
            }
        case .shortcuts:
            profiler.measure("refresh_shortcuts") {
                app.shortcutSettingsController.refreshShortcutFields()
            }
        case .appSwitcher:
            profiler.measure("refresh_switcher_toggles") {
                app.switcherCoordinator.optionsController.refreshAutoHighlightControl()
                app.switcherCoordinator.optionsController.refreshCollectionBrowsingControl()
                app.switcherCoordinator.optionsController.refreshViewerSharedAppsControl()
                app.switcherCoordinator.optionsController.refreshReopenWithoutWindowsControl()
            }
            profiler.measure("refresh_blocklist") {
                app.switcherCoordinator.assignmentControlsController.refreshSwitcherBlocklistControls()
            }
            profiler.measure("refresh_assignment") {
                app.switcherCoordinator.assignmentControlsController.refreshSwitcherAssignmentControls()
            }
        case .settings:
            profiler.measure("refresh_settings") {
                app.systemController.refreshStartAtLoginMenuItem()
                app.switcherCoordinator.optionsController.refreshViewerSharedAppsControl()
                app.switcherCoordinator.optionsController.refreshReopenWithoutWindowsControl()
            }
        case .spaces:
            break
        }
        profileResult = "result=ok tab=\(selectedTab.rawValue)"
    }

    func handleSettingsTabSelection(_ selectedTab: SettingsTab) {
        guard !app.settingsUI.isCalculatingSettingsWindowSize else {
            return
        }

        _ = ensureSettingsTabContent(for: selectedTab)
        spacesetsDebugLog("selected settings tab \(selectedTab.title)", category: "Window")
        scheduleSettingsTabLayout()
        if selectedTab == .appSwitcher {
            DispatchQueue.main.async { [weak self] in
                guard let self else {
                    return
                }
                self.refreshSelectedSettingsTabControls()
                self.app.settingsUI.appSwitcher.assignmentCandidateGrid?.layoutSubtreeIfNeeded()
                self.app.settingsUI.appSwitcher.assignmentCandidateGrid?.needsDisplay = true
                self.layoutController.repairSettingsTabLayout(reason: "app switcher selected")
                self.layoutController.spacesetsLogAppSwitcherLayout(reason: "tab selected")
            }
        }
    }

    func scheduleSettingsTabLayout() {
        guard !app.settingsUI.isSettingsTabLayoutScheduled else {
            return
        }

        app.settingsUI.isSettingsTabLayoutScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }
            self.layoutController.repairSettingsTabLayout(reason: "scheduled")
            DispatchQueue.main.async { [weak self] in
                guard let self else {
                    return
                }
                self.layoutController.repairSettingsTabLayout(reason: "scheduled second pass")
                self.app.settingsUI.isSettingsTabLayoutScheduled = false
            }
        }
    }
}
