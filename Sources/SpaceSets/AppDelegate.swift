import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSTabViewDelegate {
    static let collectionPasteboardType = NSPasteboard.PasteboardType("local.spacesets.collection-row")
    static let collectionNameColumnID = NSUserInterfaceItemIdentifier("collection-name")
    static let collectionDesktopsColumnID = NSUserInterfaceItemIdentifier("collection-desktops")
    static let switcherEveryCollectionKey = "__spacesets_every_collection__"
    static let switcherEverywhereRowID = UUID(uuidString: "8BB8D0BF-F9DF-4A44-86DE-56B0D61B0C57")!
    static let hotKeySignature: OSType = 0x53505354
    static let previousHotKeyID = RegisteredHotKey.previousCollection.rawValue
    static let nextHotKeyID = RegisteredHotKey.nextCollection.rawValue
    static let showHotKeyID = RegisteredHotKey.showWindow.rawValue
    static let windowSwitcherHotKeyID = RegisteredHotKey.windowSwitcher.rawValue
    static let restoreHotKeyID = RegisteredHotKey.restoreCollection.rawValue
    static let hotKeyCallback: EventHandlerUPP = { _, event, userData in
        guard let event,
              let userData else {
            return noErr
        }

        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr else {
            return status
        }

        let delegate = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
        DispatchQueue.main.async {
            delegate.handleRegisteredHotKey(id: hotKeyID.id)
        }
        return noErr
    }

    let store = SettingsStore()
    let spacesAPI = HammerspoonSpaces()
    var settings = AppSettings(selectedConfigurationID: nil, configurations: [])
    var displays: [DisplayInfo] = []
    var desktopSpaceIDByDisplayID: [String: [Int: SpaceID]] = [:]
    var managedDisplayIDByDisplayID: [String: String] = [:]
    var screenParametersObserver: NSObjectProtocol?
    var hotKeyEventHandler: EventHandlerRef?
    var previousHotKey: EventHotKeyRef?
    var nextHotKey: EventHotKeyRef?
    var showHotKey: EventHotKeyRef?
    var restoreHotKey: EventHotKeyRef?
    var windowSwitcherHotKey: EventHotKeyRef?
    var isCyclingCollection = false
    var isRefreshingSelection = false
    var switcherPanel: SwitcherPanel?
    var switcherStack: NSStackView?
    var switcherTitleOverlayView: NSView?
    var switcherContainerWidthConstraint: NSLayoutConstraint?
    var switcherContainerHeightConstraint: NSLayoutConstraint?
    var switcherRows: [SwitcherCollectionRow] = []
    var switcherItems: [SwitcherItem] = []
    var selectedSwitcherCollectionIndex = 0
    var selectedSwitcherIndex = 0
    var switcherKeyMonitor: Any?
    var switcherFlagsMonitor: Any?
    var switcherMouseMonitor: Any?
    var switcherGlobalMouseDownMonitor: Any?
    var switcherResignActiveObserver: NSObjectProtocol?
    var returnSwitcherCollectionIndexBeforeEverywhere: Int?
    var wasSwitcherCommandModifierDown = false
    var wasSwitcherOptionModifierDown = false
    var lastSwitcherMouseMovementTime: TimeInterval = 0
    var suppressSwitcherShortcutKeyUntil: TimeInterval = 0
    var switcherPreviousApplication: NSRunningApplication?
    var switcherPreviewedApplication: NSRunningApplication?
    var switcherAppOrderSnapshot: [NSRunningApplication] = []
    var switcherSelectedIndexByCollectionID: [UUID: Int] = [:]
    var switcherPlacementStatusCache: [String: SwitcherAppPlacementStatus] = [:]
    var switcherPlacementStatusCacheGeneration = 0
    var shouldDeferMissingSwitcherPlacementStatus = false
    var isSwitcherPreviewActivation = false
    var appUsageOrder: [String: TimeInterval] = [:]
    var highlightedSwitcherAssignmentAppIDs: Set<String> = []
    var editingCollectionNameRow: Int?
    var isPreparingCollectionNameEdit = false
    var settingsWindowDidCalculateInitialSize = false
    var isCalculatingSettingsWindowSize = false
    var builtSettingsTabs: Set<SettingsTab> = []
    var isSettingsTabLayoutScheduled = false
    var settingsWindowMouseMonitor: Any?
    var pendingSettingsScrollTabIdentifier: String?
    var pendingSettingsScrollOrigin: NSPoint?
    var pendingSettingsScrollRestorePasses = 0
    var lastSwitcherDuplicateLogSignature: String?
    var lastSwitcherDuplicateLogTime: TimeInterval = 0
    var switcherDisplayNameByPID: [pid_t: String] = [:]
    var switcherIconPathByPID: [pid_t: String] = [:]
    var switcherProcessCommandLineCache: [pid_t: String] = [:]
    var switcherProcessEnvironmentLineCache: [pid_t: String] = [:]
    var switcherParallShortcutAppsCache: [ParallShortcutApp]?

    var window: NSWindow!
    var statusItem: NSStatusItem!
    var startAtLoginMenuItem: NSMenuItem!
    var settingsTabView: NSTabView!
    var settingsTabViewHeightConstraint: NSLayoutConstraint!
    var startAtLoginCheckbox: NSSwitch!
    var collectionTableView: NSTableView!
    var monitorStack: NSStackView!
    var previousShortcutField: ShortcutField!
    var nextShortcutField: ShortcutField!
    var showShortcutField: ShortcutField!
    var restoreShortcutField: ShortcutField!
    var windowSwitcherShortcutField: ShortcutField!
    var nativeCommandTabShortcutField: ShortcutField!
    var switcherAutoHighlightCheckbox: NSSwitch!
    var switcherApplyCollectionWhileBrowsingCheckbox: NSSwitch!
    var switcherEverywhereAppsDisplayModePopup: NSPopUpButton!
    var switcherReopenRunningAppsWithoutWindowsCheckbox: NSSwitch!
    var switcherBlocklistPopup: NSPopUpButton!
    var switcherBlocklistAddButton: NSButton!
    var switcherBlocklistStack: NSStackView!
    var switcherAssignmentCandidateGrid: SwitcherAppGridView!
    var switcherAssignmentCollectionStack: NSStackView!
    var switcherAssignmentToggleAllButton: NSButton!
    var switcherAssignmentAddHighlightedButton: NSButton!
    var switcherAssignmentClearHighlightsButton: NSButton!
    var switcherAssignmentStack: NSStackView!
    var spacesScreenPopup: NSPopUpButton!
    var spacesSpaceIDField: NSTextField!
    var spacesWindowIDField: NSTextField!
    var spacesForceMoveCheckbox: NSSwitch!
    var spacesCloseMissionControlCheckbox: NSSwitch!
    var spacesWaitTimeField: NSTextField!
    var spacesCopyOutputButton: NSButton!
    var spacesOutputView: NSTextView!
    var spacesWatcherObserver: NSObjectProtocol?
    var spacesWatcherEvents: [String] = []
    var statusLabel: NSTextField!
    var desktopFields: [String: NSTextField] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        buildMenu()
        buildStatusItem()
        reloadDisplays(refreshSpaceCache: false)
        settings = store.load(displays: displays)
        spacesAPI.missionControlWaitTime = settings.spacesMissionControlWaitTime ?? spacesAPI.missionControlWaitTime
        store.save(settings)
        installHotKeyMonitors()
        installApplicationActivationObserver()
        installScreenParametersObserver()
        ensureStartAtLoginEnabled()
        SpaceSwitcher.requestAccessibilityPrompt()
        DispatchQueue.main.async { [weak self] in
            self?.refreshDesktopSpaceCache()
        }
        spacesetsDebugLog("application did finish launching", category: "Lifecycle")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopSpacesWatcher()
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
        }
        if let settingsWindowMouseMonitor {
            NSEvent.removeMonitor(settingsWindowMouseMonitor)
            self.settingsWindowMouseMonitor = nil
        }
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        removeHotKeyMonitors()
    }

    func buildMenu() {
        let menu = NSMenu()
        let appMenuItem = NSMenuItem()
        menu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenu.addItem(menuItem("Show SpaceSets", action: #selector(showSpaceSets(_:))))
        appMenu.addItem(menuItem("Restart SpaceSets", action: #selector(restartSpaceSets(_:))))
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

        startAtLoginMenuItem = menuItem("Start at Login", action: #selector(toggleStartAtLogin(_:)))
        menu.addItem(startAtLoginMenuItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("Restart SpaceSets", action: #selector(restartSpaceSets(_:))))
        let quitItem = NSMenuItem(title: "Quit SpaceSets", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quitItem.target = NSApp
        menu.addItem(quitItem)
        statusItem.menu = menu
        refreshStartAtLoginMenuItem()
    }

    func menuItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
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
