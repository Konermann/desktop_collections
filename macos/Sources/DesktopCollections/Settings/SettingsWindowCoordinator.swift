import AppKit
import SwiftUI

/// Owns the settings window. Builds each page when it is shown for the first time, and drops all of them some time after
/// the window was closed. They need more memory than the rest of the app.
final class SettingsWindowCoordinator: NSObject, NSWindowDelegate {
    /// How long a closed window waits for the user to come back, in seconds.
    var patience = 30.0

    private unowned let app: AppCoordinator
    private lazy var detail = SettingsDetailController(model: model, setup: app.missingSetup)
    private var pages: [SettingsTab: NSView] = [:]
    /// As the user left the window.
    private var lastSize: NSSize?
    private var lastRefresh: TimeInterval = 0
    private var isRefreshScheduled = false
    private var clickMonitor: Any?
    private var pendingRelease: DispatchWorkItem?

    init(app: AppCoordinator) {
        self.app = app
    }

    deinit {
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
        }
    }

    var model: SettingsWindowModel {
        app.settingsWindowModel
    }

    var selectedTab: SettingsTab {
        model.selectedTab
    }

    func buildWindow() {
        CloudRenderer.prepare()
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: SettingsWindowMetrics.preferredContentSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        // Makes the list of pages as high as the window.
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.contentViewController = SettingsSplitViewController(model: model, detail: detail)
        window.collectionBehavior = [.moveToActiveSpace]
        window.contentMinSize = SettingsWindowMetrics.minimumContentSize
        window.setContentSize(initialContentSize(on: NSScreen.main))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        app.window = window
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.endEditing(beside: event)
            return event
        }

        model.onSelectionChanged = { [weak self] _ in
            self?.showSelectedPage()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeSpaceDidChange),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        showSelectedPage()
    }

    /// Call it whenever the window goes away.
    func releaseWindowLater() {
        pendingRelease?.cancel()
        let release = DispatchWorkItem { [weak self] in
            self?.releaseWindow()
        }
        pendingRelease = release
        DispatchQueue.main.asyncAfter(deadline: .now() + patience, execute: release)
    }

    func keepWindow() {
        pendingRelease?.cancel()
        pendingRelease = nil
    }

    /// The next time, a new one opens on the same page and in the same size.
    func releaseWindow() {
        keepWindow()
        guard let window = app.window, !window.isVisible, !window.isMiniaturized else {
            return
        }
        lastSize = window.contentRect(forFrameRect: window.frame).size
        app.motionSettingsController.releasePanel()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        clickMonitor.map(NSEvent.removeMonitor)
        clickMonitor = nil
        model.onSelectionChanged = nil
        window.delegate = nil
        window.contentViewController = nil
        // AppKit also holds a window that was only hidden.
        window.close()
        app.window = nil
        pages = [:]
        detail = SettingsDetailController(model: model, setup: app.missingSetup)
        app.switcherPageModel.preview.renderer.releaseViews()
        app.usageStatisticsController.forgetHistory()
        SwitcherIconPictures.small.clear()
        app.switcherCoordinator.preparation.rest()
        desktopCollectionsDebugLog("released the settings window", category: "Window")
    }

    private func initialContentSize(on screen: NSScreen?) -> NSSize {
        let preferred = lastSize ?? SettingsWindowMetrics.preferredContentSize
        let minimum = SettingsWindowMetrics.minimumContentSize
        let available = screen?.visibleFrame.size ?? preferred
        return NSSize(
            width: max(min(preferred.width, available.width - 60), minimum.width),
            height: max(min(preferred.height, available.height - 60), minimum.height)
        )
    }

    /// From the switcher to the page where the user sorts the running apps without a place.
    func showUnsortedApps() {
        app.switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: false)
        app.showDesktopCollectionsWindow()
        model.selectTab(.collections)
        app.collectionsPageModel.refresh()
        app.collectionsPageModel.select(.unsorted)
    }

    // MARK: Pages

    private func showSelectedPage() {
        if let focused = app.window.firstResponder as? NSView, focused.isDescendant(of: detail.view) {
            app.collectionsController.commitEditing()
        }
        app.window.title = selectedTab.title
        app.switcherPageModel.preview.forgetPointer()
        detail.show(page(selectedTab), of: selectedTab)
        refreshSelectedPage()
        desktopCollectionsDebugLog("selected settings tab \(selectedTab.title)", category: "Window")
    }

    private func page(_ tab: SettingsTab) -> NSView {
        if let page = pages[tab] {
            return page
        }
        let page = DesktopCollectionsProfiler.measure(
            "SettingsWindow.buildTab",
            thresholdMs: 5,
            metadata: "tab=\(tab.rawValue)"
        ) {
            makePage(tab)
        }
        pages[tab] = page
        return page
    }

    private func makePage(_ tab: SettingsTab) -> NSView {
        switch tab {
        case .collections, .appSwitcher:
            // Both share one, so that the switcher on top stays where it is.
            pages[.collections] ?? pages[.appSwitcher] ?? hosting(SwitcherSetupPage(
                window: model,
                collections: app.collectionsPageModel,
                switcher: app.switcherPageModel
            ))
        case .desktops: hosting(DesktopsPage(model: app.desktopsPageModel, system: app.systemController))
        case .shortcuts: hosting(ShortcutsPage(controller: app.shortcutSettingsController))
        case .links: hosting(LinksPage(model: app.linksPageModel))
        case .settings: hosting(GeneralPage(system: app.systemController, updates: app.updateController))
        case .statistics: hosting(ActivityPage(controller: app.usageStatisticsController))
        case .spaces: hosting(DiagnosticsPage(
                controller: app.spacesDiagnosticsController,
                system: app.systemController,
                motion: app.motionSettingsController
            ))
        }
    }

    private func hosting(_ page: some View) -> NSView {
        let view = ScrollingHostingView(rootView: page.buttonStyle(.lively))
        view.sizingOptions = []
        return view
    }

    /// For changes from other parts of the app. Waits until they are complete.
    func refreshIfVisible() {
        guard app.window?.isVisible == true, !isRefreshScheduled else {
            return
        }
        isRefreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.isRefreshScheduled = false
            self?.refreshSelectedPage()
        }
    }

    func refreshSelectedPage() {
        guard app.window != nil else {
            return
        }
        lastRefresh = ProcessInfo.processInfo.systemUptime
        app.missingSetup.refresh()
        switch selectedTab {
        case .collections:
            app.collectionsPageModel.refresh()
            app.switcherPageModel.refresh()
        case .appSwitcher:
            app.switcherPageModel.preview.focus = nil
            app.switcherPageModel.refresh()
        case .desktops:
            app.systemController.refreshSettings()
            app.desktopsPageModel.refresh()
        case .shortcuts:
            app.shortcutSettingsController.refresh()
        case .links:
            app.linksPageModel.refresh()
        case .settings:
            app.systemController.refreshSettings()
            app.updateController.applySetting()
        case .statistics:
            app.usageStatisticsController.refresh()
        case .spaces:
            app.spacesDiagnosticsController.refresh()
        }
    }

    // MARK: Window

    /// A click beside a text field ends the editing, as in Finder.
    private func endEditing(beside click: NSEvent) {
        guard let window = app.window, click.window === window,
              let editor = window.firstResponder as? NSText, editor.isFieldEditor else {
            return
        }
        let field = editor.delegate as? NSView ?? editor
        if !field.bounds.contains(field.convert(click.locationInWindow, from: nil)) {
            app.collectionsController.commitEditing()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // Opening the window has just refreshed it.
        if ProcessInfo.processInfo.systemUptime - lastRefresh > 0.5 {
            refreshSelectedPage()
        }
    }

    /// A field that waits for a new shortcut has turned off all shortcuts.
    func windowDidResignKey(_ notification: Notification) {
        if app.hotKeyCoordinator.isEditingShortcut {
            app.window?.makeFirstResponder(nil)
        }
    }

    func windowWillMiniaturize(_ notification: Notification) {
        app.collectionsController.commitEditing()
    }

    func windowWillClose(_ notification: Notification) {
        app.collectionsController.commitEditing()
        app.hideFromDockIfNoPrimaryWindowIsVisible()
        releaseWindowLater()
    }

    /// The page "Collections" marks the visible one, and its preview shows which windows are here.
    @objc private func activeSpaceDidChange() {
        if selectedTab == .collections || selectedTab == .appSwitcher {
            refreshIfVisible()
        }
    }
}
