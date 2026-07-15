import AppKit
import Foundation

final class AppCoordinator: NSObject {
    static let collectionPasteboardType = NSPasteboard.PasteboardType("local.spacesets.collection-row")
    static let collectionNameColumnID = NSUserInterfaceItemIdentifier("collection-name")
    static let collectionDesktopsColumnID = NSUserInterfaceItemIdentifier("collection-desktops")
    static let switcherQuickAccessKey = "__spacesets_every_collection__"
    static let switcherEverywhereRowID = UUID(uuidString: "8BB8D0BF-F9DF-4A44-86DE-56B0D61B0C57")!

    let settingsService = SettingsService()
    let spaceService = SpaceService()
    lazy var workspaceNaming = WorkspaceNamingService(app: self)
    lazy var mainMenuController = MainMenuController(app: self)
    lazy var systemController = SystemController(app: self)
    lazy var hotKeyCoordinator = HotKeyCoordinator(app: self)
    lazy var spacesDiagnosticsController = SpacesDiagnosticsController(app: self)
    lazy var spacesOutputFormatter = SpacesOutputFormatter(app: self)
    lazy var spacesWindowMetadataResolver = SpacesWindowMetadataResolver(app: self)
    lazy var switcherCoordinator = SwitcherCoordinator(app: self)
    lazy var shortcutSettingsController = ShortcutSettingsController(app: self)
    lazy var collectionActionsController = CollectionActionsController(app: self)
    lazy var collectionSpaceReconciler = CollectionSpaceReconciler(app: self)
    lazy var collectionsController = CollectionsController(app: self)
    lazy var collectionsTabController = CollectionsTabController(app: self)
    lazy var linkRoutingController = LinkRoutingController(app: self)
    lazy var collectionWindowController = CollectionWindowController(app: self)
    lazy var linkRoutingSettingsController = LinkRoutingSettingsController(app: self)
    lazy var usageStatisticsController = UsageStatisticsController(app: self)
    lazy var settingsWindowCoordinator = SettingsWindowCoordinator(app: self)

    var settings: AppSettings {
        get { settingsService.current }
        set { settingsService.current = newValue }
    }

    var spacesAPI: HammerspoonSpaces {
        spaceService.spacesAPI
    }

    var displays: [DisplayInfo] {
        get { spaceService.displays }
        set { spaceService.displays = newValue }
    }

    var desktopSpaceIDByDisplayID: [String: [Int: SpaceID]] {
        get { spaceService.desktopSpaceIDByDisplayID }
        set { spaceService.desktopSpaceIDByDisplayID = newValue }
    }

    var managedDisplayIDByDisplayID: [String: String] {
        get { spaceService.managedDisplayIDByDisplayID }
        set { spaceService.managedDisplayIDByDisplayID = newValue }
    }

    var screenParametersObserver: NSObjectProtocol?
    var screenParametersRefreshWorkItem: DispatchWorkItem?
    var isCyclingCollection = false
    let settingsUI = AppUIState()

    var window: NSWindow!
    var statusItem: NSStatusItem!

    func applicationDidFinishLaunching() {
        NSApp.applicationIconImage = SpaceSetsAppIcon.make()
        NSApp.setActivationPolicy(.regular)
        PlacementDiagnostics.secureExistingLog()
        buildMenu()
        buildStatusItem()
        collectionsController.reloadDisplays(refreshSpaceCache: false)
        let nativeOrderedDisplays = spaceService.nativeSpaceOrderedDisplays()
        settingsService.load(displays: nativeOrderedDisplays)
        _ = realignGeneratedDesktopAssignments(to: nativeOrderedDisplays)
        spacesAPI.missionControlWaitTime =
            settings.spacesMissionControlWaitTime ?? spacesAPI.missionControlWaitTime
        saveSettings()
        switcherCoordinator.prepareForRuntime()
        switcherCoordinator.settingsAppSnapshotController.schedulePreload()
        linkRoutingController.prepareForRuntime()
        hotKeyCoordinator.installHotKeyMonitors()
        installApplicationActivationObserver()
        installScreenParametersObserver()
        systemController.ensureStartAtLoginEnabled()
        SpaceSwitcher.requestAccessibilityPrompt()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self else {
                return
            }
            if self.realignGeneratedDesktopAssignments() {
                self.saveSettings()
                self.collectionsController.refreshAll()
            }
            self.refreshDesktopSpaceCache()
        }
        spacesetsDebugLog("application did finish launching", category: "Lifecycle")
    }

    func applicationWillTerminate() {
        switcherCoordinator.usageController.flush()
        spacesDiagnosticsController.stopSpacesWatcher()
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
        }
        screenParametersRefreshWorkItem?.cancel()
        screenParametersRefreshWorkItem = nil
        if let settingsWindowMouseMonitor = settingsUI.settingsWindowMouseMonitor {
            NSEvent.removeMonitor(settingsWindowMouseMonitor)
            settingsUI.settingsWindowMouseMonitor = nil
        }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        hotKeyCoordinator.removeHotKeyMonitors()
    }

    func buildMenu() {
        mainMenuController.installMainMenu()
    }

    func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: "SpaceSets")
            button.toolTip = "SpaceSets"
        }

        let menu = NSMenu()
        menu.addItem(menuItem("Show SpaceSets", action: #selector(showSpaceSets(_:))))
        menu.addItem(menuItem("Window Switcher", action: #selector(openWindowSwitcher(_:))))
        menu.addItem(menuItem(
            "Previous Collection",
            target: collectionActionsController,
            action: #selector(CollectionActionsController.cyclePreviousCollection(_:))
        ))
        menu.addItem(menuItem(
            "Next Collection",
            target: collectionActionsController,
            action: #selector(CollectionActionsController.cycleNextCollection(_:))
        ))
        menu.addItem(NSMenuItem.separator())

        settingsUI.startAtLoginMenuItem = menuItem("Start at Login", target: systemController, action: #selector(SystemController.toggleStartAtLogin(_:)))
        menu.addItem(settingsUI.startAtLoginMenuItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("Restart SpaceSets", target: systemController, action: #selector(SystemController.restartSpaceSets(_:))))
        let quitItem = NSMenuItem(title: "Quit SpaceSets", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quitItem.target = NSApp
        menu.addItem(quitItem)
        statusItem.menu = menu
        systemController.refreshStartAtLoginMenuItem()
    }

    func menuItem(_ title: String, target: AnyObject? = nil, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target ?? self
        return item
    }

    func installApplicationActivationObserver() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeApplicationChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        if let frontmostApplication = NSWorkspace.shared.frontmostApplication {
            switcherCoordinator.activationController.markApplicationUsed(frontmostApplication)
        }
    }

    @objc func activeApplicationChanged(_ notification: Notification) {
        guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        guard application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !switcherCoordinator.isPreviewActivation else {
            return
        }
        switcherCoordinator.activationController.markApplicationUsed(application)
    }

    func saveSettings() {
        settingsService.save()
    }

    func setStatus(_ message: String, isError: Bool = false) {
        settingsUI.settingsWindowController.model.setStatus(message, isError: isError)
        if settingsUI.statusLabel != nil {
            settingsUI.statusLabel.stringValue = message
            settingsUI.statusLabel.textColor = isError ? .systemRed : .secondaryLabelColor
        }

        spacesetsDebugLog("\(isError ? "error" : "status"): \(message)", category: "Status")
    }

    func installScreenParametersObserver() {
        guard screenParametersObserver == nil else {
            return
        }

        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleScreenParametersRefresh()
        }
    }

    private func scheduleScreenParametersRefresh() {
        screenParametersRefreshWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else {
                return
            }
            self.collectionsController.reloadDisplays(refreshSpaceCache: false)
            let nativeOrderedDisplays = self.spaceService.nativeSpaceOrderedDisplays()
            if !self.realignGeneratedDesktopAssignments(to: nativeOrderedDisplays) {
                self.settingsService.addMissingDisplayAssignments(displays: nativeOrderedDisplays)
            }
            self.saveSettings()
            self.refreshDesktopSpaceCache()
            self.collectionsController.refreshAll()
            spacesetsDebugLog("refreshed native display mapping after screen change", category: "Spaces")
        }
        screenParametersRefreshWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }

    func refreshDesktopSpaceCache() {
        invalidateSwitcherPlacementStatusCache()

        do {
            try spaceService.refreshDesktopSpaceCache(settings: settings)
        } catch {
            NSLog("SpaceSets could not refresh desktop/space cache: \(error.localizedDescription)")
        }
    }

    @discardableResult
    private func realignGeneratedDesktopAssignments(
        to nativeOrderedDisplays: [DisplayInfo]? = nil
    ) -> Bool {
        guard settings.automaticallyManageSpacesForCollections == true else {
            return false
        }
        let nativeOrderedDisplays = nativeOrderedDisplays ?? spaceService.nativeSpaceOrderedDisplays()
        guard NativeDesktopOrder.realignGeneratedAssignments(
            &settingsService.current,
            to: nativeOrderedDisplays
        ) else {
            return false
        }
        spacesetsDebugLog(
            "realigned generated desktop assignments to native display order",
            category: "Spaces"
        )
        return true
    }

    func invalidateSwitcherPlacementStatusCache() {
        switcherCoordinator.placementService.invalidateCache()
    }

    @objc func showSpaceSets(_ sender: Any?) {
        showSpaceSetsWindow()
    }

    @objc func closeSpaceSetsWindow(_ sender: Any?) {
        if switcherCoordinator.renderer.panel?.isVisible == true {
            switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: true)
            return
        }

        window?.performClose(sender)
    }

    @objc func openWindowSwitcher(_ sender: Any?) {
        switcherCoordinator.activationController.showOrAdvanceWindowSwitcher()
    }

    func toggleSpaceSetsWindow() {
        if let window,
           window.isVisible && NSApp.isActive {
            hideSpaceSetsWindow()
        } else {
            showSpaceSetsWindow()
        }
    }

    func hideSpaceSetsWindow() {
        window?.orderOut(nil)
    }

    func showSpaceSetsWindow() {
        if window == nil {
            settingsWindowCoordinator.buildWindow()
            collectionsController.refreshAll()
        }

        if !window.isVisible {
            window.center()
        }
        settingsWindowCoordinator.refreshSelectedSettingsTabControls()
        settingsWindowCoordinator.layoutController.calculateInitialSettingsWindowSizeIfNeeded()
        SpaceSetsProfiler.measure("SettingsWindow.open", thresholdMs: 10) {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        settingsWindowCoordinator.scheduleSettingsTabLayout(reason: "window shown")
        spacesetsDebugLog(
            "show SpaceSets window selectedTab=\(settingsWindowCoordinator.selectedSettingsTab()?.title ?? "<none>")",
            category: "Window"
        )
    }

}
