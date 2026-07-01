import AppKit
import Foundation

final class AppCoordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    static let collectionPasteboardType = NSPasteboard.PasteboardType("local.spacesets.collection-row")
    static let collectionNameColumnID = NSUserInterfaceItemIdentifier("collection-name")
    static let collectionDesktopsColumnID = NSUserInterfaceItemIdentifier("collection-desktops")
    static let switcherEveryCollectionKey = "__spacesets_every_collection__"
    static let switcherEverywhereRowID = UUID(uuidString: "8BB8D0BF-F9DF-4A44-86DE-56B0D61B0C57")!

    let settingsService = SettingsService()
    let spaceService = SpaceService()
    let switcherActivationService = SwitcherActivationService()
    let switcherPlacementService = SwitcherPlacementService()
    lazy var systemController = SystemController(app: self)
    lazy var hotKeyCoordinator = HotKeyCoordinator(app: self)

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

    let switcherSession = SwitcherSessionState()
    var screenParametersObserver: NSObjectProtocol?
    var isCyclingCollection = false
    var isRefreshingSelection = false
    var switcherPanel: SwitcherPanel? {
        get { switcherSession.renderer.panel }
        set { switcherSession.renderer.panel = newValue }
    }
    var switcherStack: NSStackView? {
        get { switcherSession.renderer.stack }
        set { switcherSession.renderer.stack = newValue }
    }
    var switcherTitleOverlayView: NSView? {
        get { switcherSession.renderer.titleOverlayView }
        set { switcherSession.renderer.titleOverlayView = newValue }
    }
    var switcherContainerWidthConstraint: NSLayoutConstraint? {
        get { switcherSession.renderer.containerWidthConstraint }
        set { switcherSession.renderer.containerWidthConstraint = newValue }
    }
    var switcherContainerHeightConstraint: NSLayoutConstraint? {
        get { switcherSession.renderer.containerHeightConstraint }
        set { switcherSession.renderer.containerHeightConstraint = newValue }
    }
    var switcherRows: [SwitcherCollectionRow] {
        get { switcherSession.rows }
        set { switcherSession.rows = newValue }
    }
    var switcherItems: [SwitcherItem] {
        get { switcherSession.items }
        set { switcherSession.items = newValue }
    }
    var selectedSwitcherCollectionIndex: Int {
        get { switcherSession.selectedCollectionIndex }
        set { switcherSession.selectedCollectionIndex = newValue }
    }
    var selectedSwitcherIndex: Int {
        get { switcherSession.selectedIndex }
        set { switcherSession.selectedIndex = newValue }
    }
    var returnSwitcherCollectionIndexBeforeEverywhere: Int? {
        get { switcherSession.returnCollectionIndexBeforeEverywhere }
        set { switcherSession.returnCollectionIndexBeforeEverywhere = newValue }
    }
    var lastSwitcherMouseMovementTime: TimeInterval {
        get { switcherSession.lastMouseMovementTime }
        set { switcherSession.lastMouseMovementTime = newValue }
    }
    var suppressSwitcherShortcutKeyUntil: TimeInterval {
        get { switcherSession.suppressShortcutKeyUntil }
        set { switcherSession.suppressShortcutKeyUntil = newValue }
    }
    var switcherPreviousApplication: NSRunningApplication? {
        get { switcherSession.previousApplication }
        set { switcherSession.previousApplication = newValue }
    }
    var switcherPreviewedApplication: NSRunningApplication? {
        get { switcherSession.previewedApplication }
        set { switcherSession.previewedApplication = newValue }
    }
    var switcherAppOrderSnapshot: [NSRunningApplication] {
        get { switcherSession.appOrderSnapshot }
        set { switcherSession.appOrderSnapshot = newValue }
    }
    var switcherSelectedIndexByCollectionID: [UUID: Int] {
        get { switcherSession.selectedIndexByCollectionID }
        set { switcherSession.selectedIndexByCollectionID = newValue }
    }
    var shouldDeferMissingSwitcherPlacementStatus: Bool {
        get { switcherSession.shouldDeferMissingPlacementStatus }
        set { switcherSession.shouldDeferMissingPlacementStatus = newValue }
    }
    var isSwitcherPreviewActivation: Bool {
        get { switcherSession.isPreviewActivation }
        set { switcherSession.isPreviewActivation = newValue }
    }
    var appUsageOrder: [String: TimeInterval] {
        get { switcherSession.appUsageOrder }
        set { switcherSession.appUsageOrder = newValue }
    }
    var highlightedSwitcherAssignmentAppIDs: Set<String> {
        get { switcherSession.highlightedAssignmentAppIDs }
        set { switcherSession.highlightedAssignmentAppIDs = newValue }
    }
    var editingCollectionNameRow: Int?
    var isPreparingCollectionNameEdit = false
    let settingsUI = AppUIState()
    var lastSwitcherDuplicateLogSignature: String? {
        get { switcherSession.lastDuplicateLogSignature }
        set { switcherSession.lastDuplicateLogSignature = newValue }
    }
    var lastSwitcherDuplicateLogTime: TimeInterval {
        get { switcherSession.lastDuplicateLogTime }
        set { switcherSession.lastDuplicateLogTime = newValue }
    }
    var switcherDisplayNameByPID: [pid_t: String] {
        get { switcherSession.appIdentityService.displayNameByPID }
        set { switcherSession.appIdentityService.displayNameByPID = newValue }
    }
    var switcherIconPathByPID: [pid_t: String] {
        get { switcherSession.appIdentityService.iconPathByPID }
        set { switcherSession.appIdentityService.iconPathByPID = newValue }
    }
    var switcherProcessCommandLineCache: [pid_t: String] {
        get { switcherSession.appIdentityService.processCommandLineCache }
        set { switcherSession.appIdentityService.processCommandLineCache = newValue }
    }
    var switcherProcessEnvironmentLineCache: [pid_t: String] {
        get { switcherSession.appIdentityService.processEnvironmentLineCache }
        set { switcherSession.appIdentityService.processEnvironmentLineCache = newValue }
    }
    var switcherParallShortcutAppsCache: [ParallShortcutApp]? {
        get { switcherSession.appIdentityService.parallShortcutAppsCache }
        set { switcherSession.appIdentityService.parallShortcutAppsCache = newValue }
    }

    var window: NSWindow!
    var statusItem: NSStatusItem!

    func applicationDidFinishLaunching() {
        NSApp.setActivationPolicy(.accessory)
        buildMenu()
        buildStatusItem()
        reloadDisplays(refreshSpaceCache: false)
        settingsService.load(displays: displays)
        spacesAPI.missionControlWaitTime =
            settings.spacesMissionControlWaitTime ?? spacesAPI.missionControlWaitTime
        saveSettings()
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
        stopSpacesWatcher()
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
        menu.addItem(menuItem("Previous Collection", action: #selector(cyclePreviousCollection(_:))))
        menu.addItem(menuItem("Next Collection", action: #selector(cycleNextCollection(_:))))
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
            markApplicationUsed(frontmostApplication)
        }
    }

    @objc func activeApplicationChanged(_ notification: Notification) {
        guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        markApplicationUsed(application)
    }
}
