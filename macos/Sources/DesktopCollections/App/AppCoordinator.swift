import AppKit
import ApplicationServices
import Foundation

final class AppCoordinator: NSObject {
    static let collectionPasteboardType = NSPasteboard.PasteboardType("io.github.konermann.desktopcollections.collection-row")
    static let collectionNameColumnID = NSUserInterfaceItemIdentifier("collection-name")
    static let collectionDesktopsColumnID = NSUserInterfaceItemIdentifier("collection-desktops")
    static let switcherQuickAccessKey = "__desktopcollections_every_collection__"
    static let switcherSearchOnlyKey = "__desktopcollections_search_only__"
    static let switcherGlobalCollectionKeys: Set<String> = [
        switcherQuickAccessKey,
        switcherSearchOnlyKey
    ]
    static let switcherEverywhereRowID = UUID(uuidString: "8BB8D0BF-F9DF-4A44-86DE-56B0D61B0C57")!

    let settingsService = SettingsService()
    let spaceService = SpaceService()
    lazy var workspaceNaming = WorkspaceNamingService(app: self)
    lazy var mainMenuController = MainMenuController(app: self)
    lazy var systemController = SystemController(app: self)
    lazy var updateController = UpdateController(app: self)
    lazy var sessionLifecycleController = SessionLifecycleController(app: self)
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
    lazy var appleEventURLDeliveryService = AppleEventURLDeliveryService()
    lazy var linkRoutingController = LinkRoutingController(app: self)
    lazy var routedApplicationResolver = RoutedApplicationResolver(app: self)
    lazy var applicationLinkLauncher = ApplicationLinkLauncher(app: self, resolver: routedApplicationResolver)
    lazy var applicationLinkDeliveryService = ApplicationLinkDeliveryService(
        app: self,
        resolver: routedApplicationResolver
    )
    lazy var codeLinkRoutingController = CodeLinkRoutingController(
        app: self,
        applicationResolver: routedApplicationResolver,
        deliveryService: applicationLinkDeliveryService
    )
    lazy var applicationLinkRoutingController = ApplicationLinkRoutingController(
        app: self,
        resolver: routedApplicationResolver,
        deliveryService: applicationLinkDeliveryService
    )
    lazy var incomingURLCoordinator = IncomingURLCoordinator(app: self)
    lazy var linkCollectionResolver = LinkCollectionResolver(app: self)
    lazy var linkAlertController = LinkAlertController()
    lazy var collectionWindowController = CollectionWindowController(app: self)
    lazy var linkRoutingSettingsController = LinkRoutingSettingsController(app: self)
    lazy var codeLinkSettingsController = CodeLinkSettingsController(app: self)
    lazy var applicationLinkSettingsController = ApplicationLinkSettingsController(app: self)
    lazy var usageStatisticsController = UsageStatisticsController(app: self)
    lazy var settingsWindowCoordinator = SettingsWindowCoordinator(app: self)
    lazy var onboardingCoordinator = OnboardingCoordinator(app: self)

    private(set) var isConsentedRuntimeActive = false
    private var applicationActivationObserverInstalled = false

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
    private var hasUnsavedSettingsChanges = false
    let settingsUI = AppUIState()

    var window: NSWindow!
    var statusItem: NSStatusItem!

    func applicationDidFinishLaunching() {
        NSApp.setActivationPolicy(.accessory)
        AXUIElement.limitWaitingForOtherApps()
        buildMenu()
        buildStatusItem()
        collectionsController.reloadDisplays(refreshSpaceCache: false)
        settingsService.load(displays: displays)
        spacesAPI.missionControlWaitTime =
            settings.spacesMissionControlWaitTime ?? spacesAPI.missionControlWaitTime
        if let loadProblem = settingsService.loadProblem {
            setStatus(loadProblem, isError: true)
        } else {
            saveSettings()
        }
        if OnboardingPolicy.requiresOnboarding(settings: settings) {
            onboardingCoordinator.show()
            incomingURLCoordinator.prepareForWelcomeWindow()
        } else {
            startConsentedRuntime(requestAccessibility: false)
        }
        systemController.logStart()
    }

    func completeOnboarding(with choices: OnboardingChoices) {
        settings.onboardingVersion = OnboardingPolicy.currentVersion
        settings.codeLinkRoutingEnabled = choices.routeCodeLinks
        settings.switcherUsageTrackingEnabled = choices.storeUsageStatistics
        settings.automaticUpdatesEnabled = choices.installUpdates ? true : nil
        saveSettings()
        updateController.applySetting()
        onboardingCoordinator.dismiss()
        systemController.setStartAtLoginEnabled(choices.startAtLogin, reportsStatus: false)
        startConsentedRuntime(requestAccessibility: choices.requestAccessibility)
        codeLinkRoutingController.applySetting()
    }

    func startConsentedRuntime(requestAccessibility: Bool) {
        guard !isConsentedRuntimeActive else {
            if requestAccessibility {
                SpaceSwitcher.requestAccessibilityPrompt()
            }
            return
        }

        isConsentedRuntimeActive = true
        let nativeOrderedDisplays = spaceService.nativeSpaceOrderedDisplays()
        let didModifyAssignments = realignGeneratedDesktopAssignments(to: nativeOrderedDisplays)
        if !didModifyAssignments {
            settingsService.addMissingDisplayAssignments(displays: nativeOrderedDisplays)
        }
        if settingsService.loadProblem == nil {
            saveSettings()
        }
        switcherCoordinator.prepareForRuntime()
        switcherCoordinator.settingsAppSnapshotController.schedulePreload()
        switcherCoordinator.placementSnapshotController.start()
        incomingURLCoordinator.prepareForRuntime()
        hotKeyCoordinator.installHotKeyMonitors()
        sessionLifecycleController.start()
        installApplicationActivationObserver()
        installScreenParametersObserver()
        updateController.start()
        if requestAccessibility {
            SpaceSwitcher.requestAccessibilityPrompt()
        }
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
        desktopCollectionsDebugLog("consented runtime prepared", category: "Lifecycle")
    }

    func applicationWillTerminate() {
        _ = settingsService.flush()
        if isConsentedRuntimeActive {
            switcherCoordinator.usageController.flush()
            switcherCoordinator.placementSnapshotController.stop()
            sessionLifecycleController.stop()
            hotKeyCoordinator.removeHotKeyMonitors()
        }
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
    }

    func buildMenu() {
        mainMenuController.installMainMenu()
    }

    func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: "Desktop Collections")
            button.toolTip = "Desktop Collections"
        }

        let menu = NSMenu()
        menu.addItem(menuItem("Show Desktop Collections", action: #selector(showDesktopCollections(_:))))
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
        menu.addItem(menuItem("Restart Desktop Collections", target: systemController, action: #selector(SystemController.restartDesktopCollections(_:))))
        let quitItem = NSMenuItem(title: "Quit Desktop Collections", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quitItem.target = NSApp
        menu.addItem(quitItem)
        menu.delegate = systemController
        statusItem.menu = menu
    }

    func menuItem(_ title: String, target: AnyObject? = nil, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target ?? self
        return item
    }

    func installApplicationActivationObserver() {
        guard !applicationActivationObserverInstalled else {
            return
        }
        applicationActivationObserverInstalled = true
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
        hotKeyCoordinator.installCollectionShortcuts()
        guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        guard application.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return
        }
        switcherCoordinator.activationController.markApplicationUsed(application)
        switcherCoordinator.placementSnapshotController.scheduleRefresh()
    }

    @discardableResult
    func saveSettings() -> Bool {
        settingsService.scheduleSave { [weak self] succeeded in
            DispatchQueue.main.async {
                guard let self else {
                    return
                }
                self.hasUnsavedSettingsChanges = !succeeded
                if !succeeded {
                    self.setStatus("Could not save settings. The previous settings file was left unchanged.", isError: true)
                }
            }
        }
        return true
    }

    @discardableResult
    func flushSettings() -> Bool {
        let succeeded = settingsService.flush()
        hasUnsavedSettingsChanges = !succeeded
        if !succeeded {
            setStatus("Could not save settings. The previous settings file was left unchanged.", isError: true)
        }
        return succeeded
    }

    func setStatus(_ message: String, isError: Bool = false) {
        let effectiveIsError = isError || hasUnsavedSettingsChanges
        let effectiveMessage = hasUnsavedSettingsChanges && !isError ?
            "\(message) Settings changes are active only for this session because they could not be saved." :
            message
        settingsUI.settingsWindowController.model.setStatus(
            effectiveMessage,
            isError: effectiveIsError
        )
        if settingsUI.statusLabel != nil {
            settingsUI.statusLabel.stringValue = effectiveMessage
            settingsUI.statusLabel.textColor = effectiveIsError ? .systemRed : .secondaryLabelColor
        }

        desktopCollectionsDebugLog(
            "\(effectiveIsError ? "error" : "status"): \(effectiveMessage)",
            category: "Status"
        )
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
        if switcherCoordinator.renderer.panel?.isVisible == true {
            switcherCoordinator.activationController.hideWindowSwitcher(restoreCollection: false)
        }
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
            desktopCollectionsDebugLog("refreshed native display mapping after screen change", category: "Spaces")
        }
        screenParametersRefreshWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }

    func refreshDesktopSpaceCache() {
        invalidateSwitcherPlacementStatusCache()
        updateDesktopSpaceMap()
    }

    /// Follows changes made in Mission Control. Keeps the known windows when nothing changed.
    func updateDesktopSpaceMap() {
        do {
            if try spaceService.refreshDesktopSpaceMap() {
                invalidateSwitcherPlacementStatusCache()
            }
        } catch {
            desktopCollectionsDebugLog("could not map desktops error=\(error.localizedDescription)", category: "Spaces")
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
        desktopCollectionsDebugLog(
            "realigned generated desktop assignments to native display order",
            category: "Spaces"
        )
        return true
    }

    func invalidateSwitcherPlacementStatusCache() {
        switcherCoordinator.placementService.invalidateCache()
        switcherCoordinator.placementSnapshotController.invalidate()
    }

    @objc func showDesktopCollections(_ sender: Any?) {
        showDesktopCollectionsWindow()
    }

    @objc func closeDesktopCollectionsWindow(_ sender: Any?) {
        if switcherCoordinator.renderer.panel?.isVisible == true {
            switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: true)
            return
        }

        window?.performClose(sender)
    }

    @objc func openWindowSwitcher(_ sender: Any?) {
        guard requireConsentedRuntime() else { return }
        switcherCoordinator.activationController.showOrAdvanceWindowSwitcher()
    }

    func toggleDesktopCollectionsWindow() {
        if let window,
           window.isVisible && NSApp.isActive {
            hideDesktopCollectionsWindow()
        } else {
            showDesktopCollectionsWindow()
        }
    }

    func hideDesktopCollectionsWindow() {
        collectionsController.commitEditing()
        window?.orderOut(nil)
        hideFromDockIfNoPrimaryWindowIsVisible()
    }

    func showDesktopCollectionsWindow() {
        guard requireConsentedRuntime() else { return }
        showInDockForPrimaryWindow()
        if window == nil {
            settingsWindowCoordinator.buildWindow()
            collectionsController.refreshAll()
        }

        if !window.isVisible {
            window.center()
        }
        settingsWindowCoordinator.refreshSelectedSettingsTabControls()
        settingsWindowCoordinator.layoutController.calculateInitialSettingsWindowSizeIfNeeded()
        DesktopCollectionsProfiler.measure("SettingsWindow.open", thresholdMs: 10) {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
        settingsWindowCoordinator.scheduleSettingsTabLayout(reason: "window shown")
        desktopCollectionsDebugLog(
            "show Desktop Collections window selectedTab=\(settingsWindowCoordinator.selectedSettingsTab()?.title ?? "<none>")",
            category: "Window"
        )
    }

    func showInDockForPrimaryWindow() {
        guard NSApp.setActivationPolicy(.regular) else {
            desktopCollectionsDebugLog(
                "could not switch to regular activation policy",
                category: "Lifecycle"
            )
            return
        }
    }

    func hideFromDockIfNoPrimaryWindowIsVisible() {
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.window?.isVisible != true,
                  !self.onboardingCoordinator.isVisible else {
                return
            }
            guard NSApp.setActivationPolicy(.accessory) else {
                desktopCollectionsDebugLog(
                    "could not switch to accessory activation policy",
                    category: "Lifecycle"
                )
                return
            }
        }
    }

    @discardableResult
    func requireConsentedRuntime() -> Bool {
        guard isConsentedRuntimeActive else {
            onboardingCoordinator.show()
            return false
        }
        return true
    }

}
