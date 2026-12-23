import AppKit
import Foundation
import SwiftUI

final class SettingsWindowCoordinator: NSObject, SettingsTabContentProvider, NSWindowDelegate {
    private unowned let app: AppCoordinator
    private var layoutRequestGeneration = 0
    lazy var layoutController = SettingsWindowLayoutController(app: app, coordinator: self)

    init(app: AppCoordinator) {
        self.app = app
    }

    func buildWindow() {
        app.window = NSWindow(
            contentRect: NSRect(origin: .zero, size: SettingsWindowMetrics.preferredContentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        app.window.title = "Desktop Collections"
        app.window.collectionBehavior = [.moveToActiveSpace]
        app.window.contentMinSize = SettingsWindowMetrics.minimumContentSize
        app.window.isReleasedWhenClosed = false
        app.window.delegate = self
        app.window.center()

        app.settingsUI.settingsWindowController.reset(to: .collections)
        app.settingsUI.settingsWindowController.onSelectionChanged = { [weak self] tab in
            self?.handleSettingsTabSelection(tab)
        }
        _ = ensureSettingsTabContent(for: .collections)

        let rootView = DesktopCollectionsSettingsRootView(
            model: app.settingsUI.settingsWindowController.model,
            contentProvider: self
        )
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        app.window.contentView = hostingView

        installSettingsWindowMouseMonitor()
        app.window.orderOut(nil)
    }

    func windowDidResize(_ notification: Notification) {
        guard app.window?.isVisible == true,
              !app.settingsUI.isCalculatingSettingsWindowSize else {
            return
        }

        layoutController.preserveSelectedSettingsTabScrollPosition()
        let delay = app.window?.inLiveResize == true ? 0.08 : 0
        scheduleSettingsTabLayout(reason: "window resized", delay: delay)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        scheduleSettingsTabLayout(reason: "live resize ended")
    }

    func windowDidChangeScreen(_ notification: Notification) {
        scheduleSettingsTabLayout(reason: "window screen changed")
    }

    func windowWillClose(_ notification: Notification) {
        app.collectionsController.commitEditing()
        app.hideFromDockIfNoPrimaryWindowIsVisible()
    }

    func windowWillMiniaturize(_ notification: Notification) {
        app.collectionsController.commitEditing()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        refreshSelectedSettingsTabControls()
    }

    /// A field that waits for a new shortcut has turned off all shortcuts.
    func windowDidResignKey(_ notification: Notification) {
        if app.hotKeyCoordinator.isEditingShortcut {
            app.window?.makeFirstResponder(nil)
        }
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
              app.settingsUI.appSwitcher.assignmentCandidateGrid != nil else {
            return false
        }

        let fixedGrids = [
            app.settingsUI.appSwitcher.assignmentCandidateGrid,
            app.settingsUI.appSwitcher.windowPerCollectionGrid,
            app.settingsUI.appSwitcher.allDesktopsGrid,
            app.settingsUI.appSwitcher.configuredAppsGrid
        ].compactMap { $0 }
        let grids = fixedGrids + app.settingsUI.appSwitcher.assignmentBucketGrids
        let windowGrids = grids.filter { $0.window === event.window }
        let hitGrid: SwitcherAppGridView? = event.window?.contentView.flatMap { contentView in
            let hitTestPoint = contentView.superview.map {
                $0.convert(event.locationInWindow, from: nil)
            } ?? contentView.convert(event.locationInWindow, from: nil)
            guard let hitView = contentView.hitTest(hitTestPoint) else {
                return nil
            }
            return windowGrids.first { grid in
                hitView === grid || hitView.isDescendant(of: grid)
            }
        }

        if let hitGrid {
            let point = hitGrid.convert(event.locationInWindow, from: nil)
            if hitGrid.handleVisibleMouseDown(at: point) {
                return true
            }
        }

        for grid in windowGrids where grid !== hitGrid {
            let point = grid.convert(event.locationInWindow, from: nil)
            if grid.handleVisibleMouseDown(at: point) {
                return true
            }
        }
        return false
    }

    func routeCollectionNameClick(_ event: NSEvent) -> Bool {
        guard event.clickCount >= 2,
              selectedSettingsTab() == .collections,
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

        app.collectionsController.editCollectionName(at: row)
        return true
    }

    func settingsContentView(for tab: SettingsTab) -> NSView {
        ensureSettingsTabContent(for: tab)
    }

    func ensureSettingsTabContent(for tab: SettingsTab) -> NSView {
        app.settingsUI.settingsWindowController.contentView(for: tab) {
            DesktopCollectionsProfiler.measure(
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
        case .links:
            return app.linkRoutingSettingsController.makeLinksTab()
        case .statistics:
            return app.usageStatisticsController.makeStatisticsTab()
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

        switch selectedTab {
        case .collections:
            app.collectionsController.refreshCollectionsTabControls()
        case .shortcuts:
            app.shortcutSettingsController.refreshShortcutFields()
        case .appSwitcher:
            app.switcherCoordinator.optionsController.refreshCollectionBrowsingControl()
            app.switcherCoordinator.optionsController.refreshViewerSharedAppsControl()
            app.switcherCoordinator.optionsController.refreshReopenWithoutWindowsControl()
            app.switcherCoordinator.assignmentControlsController.refreshAppSwitcherControlsIfNeeded()
        case .links:
            app.linkRoutingSettingsController.refreshControls()
        case .statistics:
            app.usageStatisticsController.refreshControls()
        case .settings:
            app.systemController.refreshStartAtLoginMenuItem()
            app.systemController.refreshAutomaticSpaceManagementSwitch()
            app.updateController.applySetting()
            app.switcherCoordinator.optionsController.refreshCollectionBrowsingControl()
            app.switcherCoordinator.optionsController.refreshViewerSharedAppsControl()
            app.switcherCoordinator.optionsController.refreshReopenWithoutWindowsControl()
            app.switcherCoordinator.optionsController.refreshQuickAccessDuplicateConnectionsControl()
            app.switcherCoordinator.optionsController.refreshAdaptiveAppSizingControl()
            app.switcherCoordinator.optionsController.refreshFitIconSizesToAvailableSpaceControl()
            app.switcherCoordinator.optionsController.refreshIconSizeRangeControls()
            app.switcherCoordinator.optionsController.refreshSearchAllCollectionsControl()
        case .spaces:
            break
        }
    }

    func handleSettingsTabSelection(_ selectedTab: SettingsTab) {
        guard !app.settingsUI.isCalculatingSettingsWindowSize else {
            return
        }

        _ = ensureSettingsTabContent(for: selectedTab)
        desktopCollectionsDebugLog("selected settings tab \(selectedTab.title)", category: "Window")
        layoutController.clearPendingSettingsTabScrollPosition()
        if selectedTab != .appSwitcher && selectedTab != .statistics {
            refreshSelectedSettingsTabControls()
        }
        scheduleSettingsTabLayout(reason: "tab selected", scrollToTop: true)
        if selectedTab == .appSwitcher {
            DispatchQueue.main.async { [weak self] in
                guard let self else {
                    return
                }
                self.refreshSelectedSettingsTabControls()
                self.app.settingsUI.appSwitcher.assignmentCandidateGrid?.layoutSubtreeIfNeeded()
                self.app.settingsUI.appSwitcher.assignmentCandidateGrid?.needsDisplay = true
                self.app.settingsUI.appSwitcher.windowPerCollectionGrid?.layoutSubtreeIfNeeded()
                self.app.settingsUI.appSwitcher.windowPerCollectionGrid?.needsDisplay = true
                self.app.settingsUI.appSwitcher.allDesktopsGrid?.layoutSubtreeIfNeeded()
                self.app.settingsUI.appSwitcher.allDesktopsGrid?.needsDisplay = true
                self.app.settingsUI.appSwitcher.configuredAppsGrid?.layoutSubtreeIfNeeded()
                self.app.settingsUI.appSwitcher.configuredAppsGrid?.needsDisplay = true
                self.scheduleSettingsTabLayout(reason: "app switcher selected", scrollToTop: true)
            }
        } else if selectedTab == .statistics {
            DispatchQueue.main.async { [weak self] in
                self?.app.usageStatisticsController.refreshControls()
                self?.scheduleSettingsTabLayout(reason: "statistics selected", scrollToTop: true)
            }
        }
    }

    func scheduleSettingsTabLayout(
        reason: String = "scheduled",
        delay: TimeInterval = 0,
        scrollToTop: Bool = false
    ) {
        layoutRequestGeneration &+= 1
        let generation = layoutRequestGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else {
                return
            }
            guard generation == self.layoutRequestGeneration else {
                return
            }
            self.layoutController.repairSettingsTabLayout(reason: reason, scrollToTop: scrollToTop)
        }
    }
}
