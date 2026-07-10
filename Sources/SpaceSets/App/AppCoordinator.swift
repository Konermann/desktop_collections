import AppKit
import Foundation

final class AppCoordinator: NSObject {
    static let collectionPasteboardType = NSPasteboard.PasteboardType("local.spacesets.collection-row")
    static let collectionNameColumnID = NSUserInterfaceItemIdentifier("collection-name")
    static let collectionDesktopsColumnID = NSUserInterfaceItemIdentifier("collection-desktops")
    static let switcherEveryCollectionKey = "__spacesets_every_collection__"
    static let switcherEverywhereRowID = UUID(uuidString: "8BB8D0BF-F9DF-4A44-86DE-56B0D61B0C57")!

    let settingsService = SettingsService()
    let spaceService = SpaceService()
    lazy var systemController = SystemController(app: self)
    lazy var hotKeyCoordinator = HotKeyCoordinator(app: self)
    lazy var spacesDiagnosticsController = SpacesDiagnosticsController(app: self)
    lazy var spacesOutputFormatter = SpacesOutputFormatter(app: self)
    lazy var switcherCoordinator = SwitcherCoordinator(app: self)
    lazy var shortcutSettingsController = ShortcutSettingsController(app: self)
    lazy var collectionActionsController = CollectionActionsController(app: self)
    lazy var collectionsController = CollectionsController(app: self)
    lazy var collectionsTabController = CollectionsTabController(app: self)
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
    var isCyclingCollection = false
    let settingsUI = AppUIState()

    var window: NSWindow!
    var statusItem: NSStatusItem!

    func applicationDidFinishLaunching() {
        NSApp.setActivationPolicy(.accessory)
        PlacementDiagnostics.secureExistingLog()
        buildMenu()
        buildStatusItem()
        collectionsController.reloadDisplays(refreshSpaceCache: false)
        settingsService.load(displays: displays)
        spacesAPI.missionControlWaitTime =
            settings.spacesMissionControlWaitTime ?? spacesAPI.missionControlWaitTime
        saveSettings()
        switcherCoordinator.prepareForRuntime()
        hotKeyCoordinator.installHotKeyMonitors()
        installApplicationActivationObserver()
        installScreenParametersObserver()
        systemController.ensureStartAtLoginEnabled()
        SpaceSwitcher.requestAccessibilityPrompt()
        DispatchQueue.main.async { [weak self] in
            self?.refreshDesktopSpaceCache()
        }
        spacesetsDebugLog("application did finish launching", category: "Lifecycle")
    }

    func applicationWillTerminate() {
        spacesDiagnosticsController.stopSpacesWatcher()
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
        }
        if let settingsWindowMouseMonitor = settingsUI.settingsWindowMouseMonitor {
            NSEvent.removeMonitor(settingsWindowMouseMonitor)
            settingsUI.settingsWindowMouseMonitor = nil
        }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        hotKeyCoordinator.removeHotKeyMonitors()
    }

    func buildMenu() {
        let menu = NSMenu()
        let appMenuItem = NSMenuItem()
        menu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenu.addItem(menuItem("Show SpaceSets", action: #selector(showSpaceSets(_:))))
        appMenu.addItem(menuItem("Restart SpaceSets", target: systemController, action: #selector(SystemController.restartSpaceSets(_:))))
        let quitItem = NSMenuItem(title: "Quit SpaceSets", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.target = NSApp
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu

        let fileMenuItem = NSMenuItem()
        menu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        let closeItem = NSMenuItem(title: "Close Window", action: #selector(closeSpaceSetsWindow(_:)), keyEquivalent: "w")
        closeItem.target = self
        fileMenu.addItem(closeItem)
        fileMenuItem.submenu = fileMenu

        let editMenuItem = NSMenuItem()
        menu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = menu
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
            self?.collectionsController.reloadDisplays()
            self?.collectionsController.refreshAll()
        }
    }

    func refreshDesktopSpaceCache() {
        invalidateSwitcherPlacementStatusCache()

        do {
            try spaceService.refreshDesktopSpaceCache(settings: settings)
        } catch {
            NSLog("SpaceSets could not refresh desktop/space cache: \(error.localizedDescription)")
        }
    }

    func invalidateSwitcherPlacementStatusCache() {
        switcherCoordinator.placementService.invalidateCache()
    }

    @objc func showSpaceSets(_ sender: Any?) {
        showSpaceSetsWindow()
    }

    @objc func closeSpaceSetsWindow(_ sender: Any?) {
        if switcherCoordinator.panel?.isVisible == true {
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
            window.orderOut(nil)
        } else {
            showSpaceSetsWindow()
        }
    }

    func showSpaceSetsWindow() {
        let profiler = SpaceSetsProfiler(
            "SettingsWindow.open",
            metadata: "windowExists=\(window != nil) visible=\(window?.isVisible == true) selectedTab=\(settingsWindowCoordinator.selectedSettingsTab()?.rawValue ?? "<none>")"
        )
        var profileResult = "result=unknown"
        defer {
            profiler.end(profileResult)
        }

        if window == nil {
            profiler.measure("build_window") {
                settingsWindowCoordinator.buildWindow()
            }
            profiler.measure("refresh_all_after_build") {
                collectionsController.refreshAll()
            }
        }

        if !window.isVisible {
            profiler.measure("center_window") {
                window.center()
            }
        }
        profiler.measure("refresh_selected_tab_controls", metadata: "selectedTab=\(settingsWindowCoordinator.selectedSettingsTab()?.rawValue ?? "<none>")") {
            settingsWindowCoordinator.refreshSelectedSettingsTabControls()
        }
        profiler.measure("calculate_initial_size") {
            settingsWindowCoordinator.layoutController.calculateInitialSettingsWindowSizeIfNeeded()
        }
        profiler.measure("show_window") {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        profiler.measure("schedule_layout") {
            settingsWindowCoordinator.scheduleSettingsTabLayout()
        }
        DispatchQueue.main.async { [weak self] in
            self?.settingsWindowCoordinator.layoutController.repairSettingsTabLayout(reason: "window shown")
        }
        spacesetsDebugLog(
            "show SpaceSets window selectedTab=\(settingsWindowCoordinator.selectedSettingsTab()?.title ?? "<none>")",
            category: "Window"
        )
        profileResult = "result=shown selectedTab=\(settingsWindowCoordinator.selectedSettingsTab()?.rawValue ?? "<none>")"
    }

}
