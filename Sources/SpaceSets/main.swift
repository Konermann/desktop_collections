import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

struct DesktopConfiguration: Codable, Equatable {
    var id: UUID
    var name: String
    var assignments: [String: Int]
}

struct KeyboardShortcut: Codable, Equatable {
    var keyCode: UInt16
    var modifierRawValue: UInt
    var keyName: String

    static let defaultPrevious = KeyboardShortcut(
        keyCode: 123,
        modifierRawValue: shortcutModifiers([.control, .option]).rawValue,
        keyName: "Left"
    )
    static let defaultNext = KeyboardShortcut(
        keyCode: 124,
        modifierRawValue: shortcutModifiers([.control, .option]).rawValue,
        keyName: "Right"
    )
    static let defaultShow = KeyboardShortcut(
        keyCode: 126,
        modifierRawValue: shortcutModifiers([.control, .option]).rawValue,
        keyName: "Up"
    )
    static let defaultWindowSwitcher = KeyboardShortcut(
        keyCode: 48,
        modifierRawValue: shortcutModifiers([.option]).rawValue,
        keyName: "Tab"
    )
    static let legacyWindowSwitcher = KeyboardShortcut(
        keyCode: 48,
        modifierRawValue: shortcutModifiers([.command, .option]).rawValue,
        keyName: "Tab"
    )
    static let defaultNativeCommandTab = KeyboardShortcut(
        keyCode: 48,
        modifierRawValue: shortcutModifiers([.command]).rawValue,
        keyName: "Tab"
    )

    var displayName: String {
        var parts: [String] = []
        let modifiers = NSEvent.ModifierFlags(rawValue: modifierRawValue)
        if modifiers.contains(.control) {
            parts.append("Control")
        }
        if modifiers.contains(.option) {
            parts.append("Option")
        }
        if modifiers.contains(.shift) {
            parts.append("Shift")
        }
        if modifiers.contains(.command) {
            parts.append("Command")
        }
        parts.append(keyName)
        return parts.joined(separator: "+")
    }

    var carbonModifierFlags: UInt32 {
        var flags: UInt32 = 0
        let modifiers = NSEvent.ModifierFlags(rawValue: modifierRawValue)
        if modifiers.contains(.control) {
            flags |= UInt32(controlKey)
        }
        if modifiers.contains(.option) {
            flags |= UInt32(optionKey)
        }
        if modifiers.contains(.shift) {
            flags |= UInt32(shiftKey)
        }
        if modifiers.contains(.command) {
            flags |= UInt32(cmdKey)
        }
        return flags
    }

    static func from(event: NSEvent) -> KeyboardShortcut? {
        let modifiers = event.modifierFlags.intersection(shortcutModifiersMask)
        guard !modifiers.isEmpty else {
            return nil
        }

        return KeyboardShortcut(
            keyCode: UInt16(event.keyCode),
            modifierRawValue: modifiers.rawValue,
            keyName: keyName(for: event)
        )
    }

    func matches(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(Self.shortcutModifiersMask)
        return event.keyCode == keyCode && modifiers.rawValue == modifierRawValue
    }

    private static let shortcutModifiersMask = shortcutModifiers([.control, .option, .shift, .command])

    private static func shortcutModifiers(_ flags: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        flags.intersection(.deviceIndependentFlagsMask)
    }

    private static func keyName(for event: NSEvent) -> String {
        if let name = namedKeys[event.keyCode] {
            return name
        }

        if let characters = event.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespacesAndNewlines),
           !characters.isEmpty {
            return characters.uppercased()
        }

        return "Key \(event.keyCode)"
    }

    private static let namedKeys: [UInt16: String] = [
        0: "A",
        1: "S",
        2: "D",
        3: "F",
        4: "H",
        5: "G",
        6: "Z",
        7: "X",
        8: "C",
        9: "V",
        11: "B",
        12: "Q",
        13: "W",
        14: "E",
        15: "R",
        16: "Y",
        17: "T",
        18: "1",
        19: "2",
        20: "3",
        21: "4",
        22: "6",
        23: "5",
        24: "=",
        25: "9",
        26: "7",
        27: "-",
        28: "8",
        29: "0",
        30: "]",
        31: "O",
        32: "U",
        33: "[",
        34: "I",
        35: "P",
        37: "L",
        38: "J",
        40: "K",
        41: ";",
        42: "\\",
        43: ",",
        44: "/",
        45: "N",
        46: "M",
        47: ".",
        48: "Tab",
        50: "`",
        53: "Esc",
        123: "Left",
        124: "Right",
        125: "Down",
        126: "Up"
    ]
}

struct AppSettings: Codable {
    var selectedConfigurationID: UUID?
    var configurations: [DesktopConfiguration]
    var previousShortcut: KeyboardShortcut? = nil
    var nextShortcut: KeyboardShortcut? = nil
    var showShortcut: KeyboardShortcut? = nil
    var windowSwitcherShortcut: KeyboardShortcut? = nil
    var nativeCommandTabShortcut: KeyboardShortcut? = nil
    var switcherBlocklist: [SwitcherBlockedApp]? = nil
    var switcherCollectionApps: [String: [SwitcherKnownApp]]? = nil
    var switcherCollectionAppsAreManual: Bool? = nil
}

struct SwitcherBlockedApp: Codable, Equatable {
    var id: String
    var name: String
}

struct SwitcherKnownApp: Codable, Equatable {
    var id: String
    var name: String
}

struct SwitcherCollectionRow {
    var configurationIndex: Int
    var configuration: DesktopConfiguration
    var applications: [NSRunningApplication]
    var isNonCollection: Bool = false
}

struct DisplayInfo {
    var id: String
    var name: String
    var frame: NSRect
}

enum SpaceSetsError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let value):
            return value
        }
    }
}

final class SettingsStore {
    private let url: URL

    init() {
        let baseURL = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SpaceSets", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        self.url = baseURL.appendingPathComponent("settings.json")
    }

    func load(displays: [DisplayInfo]) -> AppSettings {
        if let data = try? Data(contentsOf: url),
           var settings = try? JSONDecoder().decode(AppSettings.self, from: data),
           !settings.configurations.isEmpty {
            migrateLegacyDefaultsIfNeeded(&settings, displays: displays)
            migrateManualSwitcherAssignmentsIfNeeded(&settings)
            normalize(&settings, displays: displays)
            ensureShortcuts(&settings)
            return settings
        }

        var settings = AppSettings(
            selectedConfigurationID: nil,
            configurations: Self.defaultConfigurations(displays: displays)
        )
        settings.selectedConfigurationID = settings.configurations.first?.id
        settings.switcherCollectionAppsAreManual = true
        ensureShortcuts(&settings)
        return settings
    }

    func save(_ settings: AppSettings) {
        do {
            let data = try JSONEncoder.pretty.encode(settings)
            try data.write(to: url, options: .atomic)
        } catch {
            NSLog("SpaceSets could not save settings: \(error.localizedDescription)")
        }
    }

    private func normalize(_ settings: inout AppSettings, displays: [DisplayInfo]) {
        let collectionCount = max(settings.configurations.count, Self.defaultCollectionCount(displays: displays))
        for index in settings.configurations.indices {
            for (displayIndex, display) in displays.enumerated() {
                if settings.configurations[index].assignments[display.id] == nil {
                    settings.configurations[index].assignments[display.id] = Self.defaultDesktopNumber(
                        displayIndex: displayIndex,
                        collectionIndex: index,
                        collectionCount: collectionCount
                    )
                }
            }
        }

        if settings.selectedConfigurationID == nil ||
            !settings.configurations.contains(where: { $0.id == settings.selectedConfigurationID }) {
            settings.selectedConfigurationID = settings.configurations.first?.id
        }
    }

    private func migrateLegacyDefaultsIfNeeded(_ settings: inout AppSettings, displays: [DisplayInfo]) {
        guard settings.configurations.indices.allSatisfy({ legacyConfigurationName(for: $0) == settings.configurations[$0].name }),
              isLegacyDefaultConfiguration(settings, displays: displays) else {
            return
        }

        settings.configurations = Self.defaultConfigurations(displays: displays)
        settings.selectedConfigurationID = settings.configurations.first?.id
    }

    private func migrateManualSwitcherAssignmentsIfNeeded(_ settings: inout AppSettings) {
        guard settings.switcherCollectionAppsAreManual != true else {
            return
        }

        settings.switcherCollectionApps = nil
        settings.switcherCollectionAppsAreManual = true
    }

    private func isLegacyDefaultConfiguration(_ settings: AppSettings, displays: [DisplayInfo]) -> Bool {
        let displayCount = max(displays.count, 1)
        for (configurationIndex, configuration) in settings.configurations.enumerated() {
            for (displayIndex, display) in displays.enumerated() {
                let legacyDesktopNumber = configurationIndex * displayCount + displayIndex + 1
                guard configuration.assignments[display.id] == legacyDesktopNumber else {
                    return false
                }
            }
        }
        return true
    }

    private func legacyConfigurationName(for index: Int) -> String {
        let letter = Character(UnicodeScalar(65 + min(index, 25))!)
        return "Configuration \(letter)"
    }

    private func ensureShortcuts(_ settings: inout AppSettings) {
        if settings.previousShortcut == nil {
            settings.previousShortcut = .defaultPrevious
        }
        if settings.nextShortcut == nil {
            settings.nextShortcut = .defaultNext
        }
        if settings.showShortcut == nil {
            settings.showShortcut = .defaultShow
        }
        if settings.windowSwitcherShortcut == nil || settings.windowSwitcherShortcut == .legacyWindowSwitcher {
            settings.windowSwitcherShortcut = .defaultWindowSwitcher
        }
        if settings.nativeCommandTabShortcut == nil {
            settings.nativeCommandTabShortcut = .defaultNativeCommandTab
        }
    }

    static func defaultConfigurations(displays: [DisplayInfo]) -> [DesktopConfiguration] {
        let collectionCount = defaultCollectionCount(displays: displays)
        return (0..<collectionCount).map { collectionIndex in
            DesktopConfiguration(
                id: UUID(),
                name: "Collection \(collectionIndex + 1)",
                assignments: defaultAssignments(
                    displays: displays,
                    collectionIndex: collectionIndex,
                    collectionCount: collectionCount
                )
            )
        }
    }

    static func defaultCollectionCount(displays: [DisplayInfo]) -> Int {
        let displayCount = max(displays.count, 1)
        return max(1, 9 / displayCount)
    }

    static func defaultAssignments(displays: [DisplayInfo], collectionIndex: Int, collectionCount: Int) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: displays.enumerated().map { displayIndex, display in
            (
                display.id,
                defaultDesktopNumber(
                    displayIndex: displayIndex,
                    collectionIndex: collectionIndex,
                    collectionCount: collectionCount
                )
            )
        })
    }

    static func defaultDesktopNumber(displayIndex: Int, collectionIndex: Int, collectionCount: Int) -> Int {
        let desktopNumber = displayIndex * collectionCount + collectionIndex + 1
        return desktopNumber <= 9 ? desktopNumber : min(displayIndex + 1, 9)
    }
}

extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

enum SpaceSwitcher {
    private static let controlKeyCode: CGKeyCode = 59
    private static let keyCodes: [Int: CGKeyCode] = [
        1: 18,
        2: 19,
        3: 20,
        4: 21,
        5: 23,
        6: 22,
        7: 26,
        8: 28,
        9: 25
    ]

    static func requestAccessibilityPrompt() {
        _ = isAccessibilityTrusted(prompt: true)
    }

    static func apply(configuration: DesktopConfiguration, displays: [DisplayInfo]) throws {
        guard !displays.isEmpty else {
            throw SpaceSetsError.message("No displays were detected.")
        }

        guard isAccessibilityTrusted(prompt: true) else {
            throw SpaceSetsError.message("Grant Accessibility access to SpaceSets, then try Apply again.")
        }

        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw SpaceSetsError.message("Could not create a keyboard event source.")
        }

        var seenDesktopNumbers = Set<Int>()
        var keyCodesToPost: [CGKeyCode] = []
        for display in displays {
            let desktopNumber = configuration.assignments[display.id] ?? 1
            guard let keyCode = keyCodes[desktopNumber] else {
                throw SpaceSetsError.message("Desktop \(desktopNumber) cannot be applied with the built-in shortcut method. Use desktops 1 through 9.")
            }

            if seenDesktopNumbers.insert(desktopNumber).inserted {
                keyCodesToPost.append(keyCode)
            }
        }

        postControlChord(keyCodesToPost, source: source)
    }

    private static func isAccessibilityTrusted(prompt: Bool) -> Bool {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt]
        return AXIsProcessTrustedWithOptions(options)
    }

    private static func postControlChord(_ keyCodes: [CGKeyCode], source: CGEventSource) {
        guard !keyCodes.isEmpty else {
            return
        }

        let flags: CGEventFlags = .maskControl
        postKey(controlKeyCode, keyDown: true, flags: flags, source: source)
        usleep(20_000)

        for keyCode in keyCodes {
            postKey(keyCode, keyDown: true, flags: flags, source: source)
            usleep(8_000)
        }

        usleep(30_000)

        for keyCode in keyCodes.reversed() {
            postKey(keyCode, keyDown: false, flags: flags, source: source)
            usleep(8_000)
        }

        postKey(controlKeyCode, keyDown: false, flags: [], source: source)
    }

    private static func postKey(_ keyCode: CGKeyCode, keyDown: Bool, flags: CGEventFlags, source: CGEventSource) {
        let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }
}

final class ShortcutField: NSTextField {
    var onBeginRecording: (() -> Void)?
    var onEndRecording: (() -> Void)?
    var onShortcutChanged: ((KeyboardShortcut) -> Bool)?
    private var committedValue = ""
    private var isRecording = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func becomeFirstResponder() -> Bool {
        true
    }

    override func resignFirstResponder() -> Bool {
        endRecording(restoreCommittedValue: true)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        beginRecording()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            cancelRecording()
            return
        }

        guard let shortcut = KeyboardShortcut.from(event: event) else {
            NSSound.beep()
            return
        }

        guard onShortcutChanged?(shortcut) == true else {
            cancelRecording()
            return
        }

        committedValue = shortcut.displayName
        endRecording(restoreCommittedValue: false)
        window?.makeFirstResponder(nil)
    }

    func setShortcut(_ shortcut: KeyboardShortcut) {
        committedValue = shortcut.displayName
        if !isRecording {
            stringValue = committedValue
        }
    }

    private func configure() {
        isEditable = false
        isSelectable = false
        isBordered = true
        drawsBackground = true
        focusRingType = .default
        alignment = .center
    }

    private func beginRecording() {
        guard !isRecording else {
            return
        }

        committedValue = stringValue
        isRecording = true
        stringValue = "Press shortcut..."
        textColor = .controlAccentColor
        onBeginRecording?()
    }

    private func cancelRecording() {
        endRecording(restoreCommittedValue: true)
        window?.makeFirstResponder(nil)
    }

    private func endRecording(restoreCommittedValue: Bool) {
        guard isRecording else {
            return
        }

        isRecording = false
        textColor = .labelColor
        if restoreCommittedValue {
            stringValue = committedValue
        }
        onEndRecording?()
    }
}

final class SwitcherPanel: NSPanel {
    var onScroll: ((NSEvent) -> Void)?

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        true
    }

    override func scrollWheel(with event: NSEvent) {
        onScroll?(event)
    }
}

final class SwitcherOverlayView: NSView {
    weak var switcherContentView: NSView?
    var onCancel: (() -> Void)?
    var onScroll: ((NSEvent) -> Void)?
    var onMouseMoved: ((NSEvent) -> Void)?

    override var acceptsFirstResponder: Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point) else {
            return nil
        }

        if let iconView = switcherIconView(at: point) {
            return iconView
        }

        return self
    }

    override func mouseDown(with event: NSEvent) {
        onCancel?()
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel?()
    }

    override func otherMouseDown(with event: NSEvent) {
        onCancel?()
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseMoved?(event)
    }

    override func mouseDragged(with event: NSEvent) {
        onMouseMoved?(event)
    }

    override func scrollWheel(with event: NSEvent) {
        onScroll?(event)
    }

    private func switcherIconView(at point: NSPoint) -> SwitcherIconView? {
        guard let switcherContentView else {
            return nil
        }

        let contentPoint = convert(point, to: switcherContentView)
        guard switcherContentView.bounds.contains(contentPoint) else {
            return nil
        }

        return switcherIconView(in: switcherContentView, at: contentPoint)
    }

    private func switcherIconView(in view: NSView, at point: NSPoint) -> SwitcherIconView? {
        for subview in view.subviews.reversed() {
            guard !subview.isHidden,
                  subview.alphaValue > 0 else {
                continue
            }

            let subviewPoint = view.convert(point, to: subview)
            guard subview.bounds.contains(subviewPoint) else {
                continue
            }

            if let iconView = subview as? SwitcherIconView {
                return iconView
            }

            if let iconView = switcherIconView(in: subview, at: subviewPoint) {
                return iconView
            }
        }

        return nil
    }
}

final class SwitcherIconView: NSView {
    var isSelected = false {
        didSet {
            needsDisplay = true
        }
    }
    var onClick: (() -> Void)?
    var onHover: (() -> Void)?
    var onMouseMoved: ((NSEvent) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for trackingArea in trackingAreas {
            removeTrackingArea(trackingArea)
        }

        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isSelected else {
            return
        }

        NSColor.controlAccentColor.withAlphaComponent(0.22).setFill()
        bounds.insetBy(dx: 3, dy: 3).roundedPath(radius: 12).fill()
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?()
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseMoved?(event)
    }

    override func mouseDragged(with event: NSEvent) {
        onMouseMoved?(event)
    }
}

extension NSRect {
    func roundedPath(radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: self, xRadius: radius, yRadius: radius)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private static let collectionPasteboardType = NSPasteboard.PasteboardType("local.spacesets.collection-row")
    private static let collectionNameColumnID = NSUserInterfaceItemIdentifier("collection-name")
    private static let collectionDesktopsColumnID = NSUserInterfaceItemIdentifier("collection-desktops")
    private static let nonCollectionConfigurationID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private static let nonCollectionName = "Non-Collection"
    private static let hotKeySignature: OSType = 0x53505354
    private static let previousHotKeyID: UInt32 = 1
    private static let nextHotKeyID: UInt32 = 2
    private static let showHotKeyID: UInt32 = 3
    private static let windowSwitcherHotKeyID: UInt32 = 4
    private static let hotKeyCallback: EventHandlerUPP = { _, event, userData in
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

    private let store = SettingsStore()
    private var settings = AppSettings(selectedConfigurationID: nil, configurations: [])
    private var displays: [DisplayInfo] = []
    private var hotKeyEventHandler: EventHandlerRef?
    private var previousHotKey: EventHotKeyRef?
    private var nextHotKey: EventHotKeyRef?
    private var showHotKey: EventHotKeyRef?
    private var windowSwitcherHotKey: EventHotKeyRef?
    private var isCyclingCollection = false
    private var isRefreshingSelection = false
    private var switcherPanel: SwitcherPanel?
    private var switcherStack: NSStackView?
    private var switcherContainerWidthConstraint: NSLayoutConstraint?
    private var switcherContainerHeightConstraint: NSLayoutConstraint?
    private var switcherRows: [SwitcherCollectionRow] = []
    private var switcherItems: [NSRunningApplication] = []
    private var selectedSwitcherCollectionIndex = 0
    private var selectedSwitcherIndex = 0
    private var switcherKeyMonitor: Any?
    private var switcherMouseMonitor: Any?
    private var switcherGlobalMouseDownMonitor: Any?
    private var switcherResignActiveObserver: NSObjectProtocol?
    private var lastSwitcherMouseMovementTime: TimeInterval = 0
    private var suppressSwitcherShortcutKeyUntil: TimeInterval = 0
    private var switcherPreviousApplication: NSRunningApplication?
    private var switcherPreviewedApplication: NSRunningApplication?
    private var switcherAppOrderSnapshot: [NSRunningApplication] = []
    private var isSwitcherPreviewActivation = false
    private var appUsageOrder: [String: TimeInterval] = [:]

    private var window: NSWindow!
    private var statusItem: NSStatusItem!
    private var startAtLoginMenuItem: NSMenuItem!
    private var collectionTableView: NSTableView!
    private var monitorStack: NSStackView!
    private var previousShortcutField: ShortcutField!
    private var nextShortcutField: ShortcutField!
    private var showShortcutField: ShortcutField!
    private var windowSwitcherShortcutField: ShortcutField!
    private var nativeCommandTabShortcutField: ShortcutField!
    private var switcherBlocklistPopup: NSPopUpButton!
    private var switcherBlocklistAddButton: NSButton!
    private var switcherBlocklistStack: NSStackView!
    private var switcherAssignmentAppPopup: NSPopUpButton!
    private var switcherAssignmentCollectionPopup: NSPopUpButton!
    private var switcherAssignmentAddButton: NSButton!
    private var switcherAssignmentStack: NSStackView!
    private var statusLabel: NSTextField!
    private var desktopFields: [String: NSTextField] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        buildMenu()
        buildStatusItem()
        reloadDisplays()
        settings = store.load(displays: displays)
        store.save(settings)
        buildWindow()
        refreshAll()
        installHotKeyMonitors()
        installApplicationActivationObserver()
        ensureStartAtLoginEnabled()
        SpaceSwitcher.requestAccessibilityPrompt()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        removeHotKeyMonitors()
    }

    private func buildMenu() {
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
        NSApp.mainMenu = menu
    }

    private func buildStatusItem() {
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

    private func menuItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func installApplicationActivationObserver() {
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

    @objc private func activeApplicationChanged(_ notification: Notification) {
        guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        markApplicationUsed(application)
    }

    private func buildWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "SpaceSets"
        window.minSize = NSSize(width: 860, height: 560)
        window.isReleasedWhenClosed = false
        window.center()

        let contentView = NSView()
        window.contentView = contentView

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 18
        root.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(root)

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 22),
            root.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -22),
            root.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            root.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -18)
        ])

        root.addArrangedSubview(makeConfigurationSection())

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.maximumNumberOfLines = 3
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        root.addArrangedSubview(statusLabel)
        statusLabel.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        window.orderOut(nil)
    }

    private func makeConfigurationSection() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        stack.addArrangedSubview(sectionTitle("Desktop Collections"))

        let contentRow = NSStackView()
        contentRow.orientation = .horizontal
        contentRow.alignment = .top
        contentRow.spacing = 18
        stack.addArrangedSubview(contentRow)

        let collectionStack = NSStackView()
        collectionStack.orientation = .vertical
        collectionStack.alignment = .leading
        collectionStack.spacing = 8

        let controls = NSStackView()
        controls.orientation = .horizontal
        controls.alignment = .centerY
        controls.spacing = 8

        let addButton = NSButton(title: "+", target: self, action: #selector(addConfiguration(_:)))
        addButton.bezelStyle = .rounded
        addButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
        addButton.toolTip = "Add a desktop collection. Uses the next default monitor-owned mapping when available, otherwise copies the selected collection."

        let removeButton = NSButton(title: "-", target: self, action: #selector(removeConfiguration(_:)))
        removeButton.bezelStyle = .rounded
        removeButton.widthAnchor.constraint(equalToConstant: 32).isActive = true
        removeButton.toolTip = "Delete the selected desktop collection."

        let refreshButton = NSButton(title: "Rescan Displays", target: self, action: #selector(refreshDisplays(_:)))
        refreshButton.bezelStyle = .rounded
        refreshButton.toolTip = "Rescan connected displays and add missing display rows to every collection."

        controls.addArrangedSubview(addButton)
        controls.addArrangedSubview(removeButton)
        controls.addArrangedSubview(refreshButton)
        collectionStack.addArrangedSubview(controls)

        collectionStack.addArrangedSubview(makeCollectionTable())
        contentRow.addArrangedSubview(collectionStack)

        let detailStack = NSStackView()
        detailStack.orientation = .vertical
        detailStack.alignment = .leading
        detailStack.spacing = 10
        detailStack.addArrangedSubview(sectionTitle("Selected Collection"))

        monitorStack = NSStackView()
        monitorStack.orientation = .vertical
        monitorStack.alignment = .leading
        monitorStack.spacing = 7
        detailStack.addArrangedSubview(monitorStack)

        detailStack.addArrangedSubview(makeShortcutSection())
        detailStack.addArrangedSubview(makeSwitcherAssignmentSection())
        detailStack.addArrangedSubview(makeSwitcherBlocklistSection())

        let actions = NSStackView()
        actions.orientation = .horizontal
        actions.alignment = .centerY
        actions.spacing = 8

        let saveButton = NSButton(title: "Save", target: self, action: #selector(saveConfiguration(_:)))
        saveButton.bezelStyle = .rounded
        saveButton.toolTip = "Save the selected collection's desktop numbers and the shortcut settings."

        let previousButton = NSButton(title: "Previous", target: self, action: #selector(cyclePreviousCollection(_:)))
        previousButton.bezelStyle = .rounded
        previousButton.toolTip = "Switch to the previous collection using the configured previous shortcut."

        let applyButton = NSButton(title: "Apply", target: self, action: #selector(applyConfiguration(_:)))
        applyButton.bezelStyle = .rounded
        applyButton.keyEquivalent = "\r"
        applyButton.toolTip = "Switch displays to the selected collection without changing the collection order."

        let nextButton = NSButton(title: "Next", target: self, action: #selector(cycleNextCollection(_:)))
        nextButton.bezelStyle = .rounded
        nextButton.toolTip = "Switch to the next collection using the configured next shortcut."

        actions.addArrangedSubview(saveButton)
        actions.addArrangedSubview(previousButton)
        actions.addArrangedSubview(applyButton)
        actions.addArrangedSubview(nextButton)
        detailStack.addArrangedSubview(actions)
        contentRow.addArrangedSubview(detailStack)

        stack.widthAnchor.constraint(greaterThanOrEqualToConstant: 900).isActive = true
        return stack
    }

    private func makeCollectionTable() -> NSView {
        collectionTableView = NSTableView()
        collectionTableView.delegate = self
        collectionTableView.dataSource = self
        collectionTableView.allowsMultipleSelection = false
        collectionTableView.usesAlternatingRowBackgroundColors = true
        collectionTableView.rowHeight = 26
        collectionTableView.registerForDraggedTypes([Self.collectionPasteboardType])
        collectionTableView.setDraggingSourceOperationMask(.move, forLocal: true)

        let nameColumn = NSTableColumn(identifier: Self.collectionNameColumnID)
        nameColumn.title = "Name"
        nameColumn.width = 170
        nameColumn.minWidth = 130
        collectionTableView.addTableColumn(nameColumn)

        let desktopsColumn = NSTableColumn(identifier: Self.collectionDesktopsColumnID)
        desktopsColumn.title = "Desktops"
        desktopsColumn.width = 110
        desktopsColumn.minWidth = 90
        collectionTableView.addTableColumn(desktopsColumn)

        let scrollView = NSScrollView()
        scrollView.documentView = collectionTableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
        scrollView.widthAnchor.constraint(equalToConstant: 310).isActive = true
        scrollView.heightAnchor.constraint(equalToConstant: 310).isActive = true
        return scrollView
    }

    private func makeShortcutSection() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7

        let previousRow = horizontalRow()
        previousShortcutField = shortcutField()
        previousShortcutField.toolTip = "Click, then press the shortcut that should switch to the previous collection."
        previousShortcutField.onBeginRecording = { [weak self] in
            self?.unregisterHotKeys()
        }
        previousShortcutField.onEndRecording = { [weak self] in
            self?.registerHotKeys()
            self?.refreshShortcutFields()
        }
        previousShortcutField.onShortcutChanged = { [weak self] shortcut in
            self?.setShortcut(shortcut, forPrevious: true) ?? false
        }
        previousRow.addArrangedSubview(formLabel("Previous"))
        previousRow.addArrangedSubview(previousShortcutField)
        stack.addArrangedSubview(previousRow)

        let nextRow = horizontalRow()
        nextShortcutField = shortcutField()
        nextShortcutField.toolTip = "Click, then press the shortcut that should switch to the next collection."
        nextShortcutField.onBeginRecording = { [weak self] in
            self?.unregisterHotKeys()
        }
        nextShortcutField.onEndRecording = { [weak self] in
            self?.registerHotKeys()
            self?.refreshShortcutFields()
        }
        nextShortcutField.onShortcutChanged = { [weak self] shortcut in
            self?.setShortcut(shortcut, forPrevious: false) ?? false
        }
        nextRow.addArrangedSubview(formLabel("Next"))
        nextRow.addArrangedSubview(nextShortcutField)
        stack.addArrangedSubview(nextRow)

        let showRow = horizontalRow()
        showShortcutField = shortcutField()
        showShortcutField.toolTip = "Click, then press the shortcut that should show or hide the SpaceSets window."
        showShortcutField.onBeginRecording = { [weak self] in
            self?.unregisterHotKeys()
        }
        showShortcutField.onEndRecording = { [weak self] in
            self?.registerHotKeys()
            self?.refreshShortcutFields()
        }
        showShortcutField.onShortcutChanged = { [weak self] shortcut in
            self?.setShowShortcut(shortcut) ?? false
        }
        showRow.addArrangedSubview(formLabel("Show App"))
        showRow.addArrangedSubview(showShortcutField)
        stack.addArrangedSubview(showRow)

        let switcherRow = horizontalRow()
        windowSwitcherShortcutField = shortcutField()
        windowSwitcherShortcutField.toolTip = "Click, then press the shortcut that should open the SpaceSets window switcher."
        windowSwitcherShortcutField.onBeginRecording = { [weak self] in
            self?.unregisterHotKeys()
        }
        windowSwitcherShortcutField.onEndRecording = { [weak self] in
            self?.registerHotKeys()
            self?.refreshShortcutFields()
        }
        windowSwitcherShortcutField.onShortcutChanged = { [weak self] shortcut in
            self?.setWindowSwitcherShortcut(shortcut) ?? false
        }
        switcherRow.addArrangedSubview(formLabel("Switcher"))
        switcherRow.addArrangedSubview(windowSwitcherShortcutField)
        stack.addArrangedSubview(switcherRow)

        let nativeRow = horizontalRow()
        nativeCommandTabShortcutField = shortcutField()
        nativeCommandTabShortcutField.toolTip = "Stored for a future native Cmd+Tab replacement. This shortcut is configurable but not active yet."
        nativeCommandTabShortcutField.onBeginRecording = { [weak self] in
            self?.unregisterHotKeys()
        }
        nativeCommandTabShortcutField.onEndRecording = { [weak self] in
            self?.registerHotKeys()
            self?.refreshShortcutFields()
        }
        nativeCommandTabShortcutField.onShortcutChanged = { [weak self] shortcut in
            self?.setNativeCommandTabShortcut(shortcut) ?? false
        }
        nativeRow.addArrangedSubview(formLabel("Old Cmd+Tab"))
        nativeRow.addArrangedSubview(nativeCommandTabShortcutField)
        stack.addArrangedSubview(nativeRow)

        return stack
    }

    private func makeSwitcherBlocklistSection() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7

        stack.addArrangedSubview(sectionTitle("Hidden Switcher Apps"))

        let pickerRow = horizontalRow()
        switcherBlocklistPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        switcherBlocklistPopup.widthAnchor.constraint(equalToConstant: 250).isActive = true
        switcherBlocklistPopup.toolTip = "Choose one of the currently visible switcher apps to hide from the SpaceSets app switcher."

        switcherBlocklistAddButton = NSButton(title: "Hide App", target: self, action: #selector(addSelectedSwitcherBlockedApp(_:)))
        switcherBlocklistAddButton.bezelStyle = .rounded
        switcherBlocklistAddButton.toolTip = "Add the selected app to the switcher blocklist."

        let refreshButton = NSButton(title: "Refresh Apps", target: self, action: #selector(refreshSwitcherBlocklistOptions(_:)))
        refreshButton.bezelStyle = .rounded
        refreshButton.toolTip = "Rescan the apps currently available to the SpaceSets switcher."

        pickerRow.addArrangedSubview(switcherBlocklistPopup)
        pickerRow.addArrangedSubview(switcherBlocklistAddButton)
        pickerRow.addArrangedSubview(refreshButton)
        stack.addArrangedSubview(pickerRow)

        switcherBlocklistStack = NSStackView()
        switcherBlocklistStack.orientation = .vertical
        switcherBlocklistStack.alignment = .leading
        switcherBlocklistStack.spacing = 4
        stack.addArrangedSubview(switcherBlocklistStack)

        return stack
    }

    private func makeSwitcherAssignmentSection() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 7

        stack.addArrangedSubview(sectionTitle("Switcher App Collections"))

        let pickerRow = horizontalRow()
        switcherAssignmentAppPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        switcherAssignmentAppPopup.widthAnchor.constraint(equalToConstant: 220).isActive = true
        switcherAssignmentAppPopup.toolTip = "Choose a currently running unassigned app to add to a switcher collection."

        switcherAssignmentCollectionPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        switcherAssignmentCollectionPopup.widthAnchor.constraint(equalToConstant: 190).isActive = true
        switcherAssignmentCollectionPopup.toolTip = "Choose the collection that should contain this app in the switcher."

        switcherAssignmentAddButton = NSButton(title: "Add", target: self, action: #selector(addSelectedSwitcherAssignedApp(_:)))
        switcherAssignmentAddButton.bezelStyle = .rounded
        switcherAssignmentAddButton.toolTip = "Add the selected app to the selected switcher collection whitelist."

        let refreshButton = NSButton(title: "Refresh Apps", target: self, action: #selector(refreshSwitcherAssignmentOptions(_:)))
        refreshButton.bezelStyle = .rounded
        refreshButton.toolTip = "Rescan currently running apps that are not assigned to any switcher collection."

        pickerRow.addArrangedSubview(switcherAssignmentAppPopup)
        pickerRow.addArrangedSubview(switcherAssignmentCollectionPopup)
        pickerRow.addArrangedSubview(switcherAssignmentAddButton)
        pickerRow.addArrangedSubview(refreshButton)
        stack.addArrangedSubview(pickerRow)

        switcherAssignmentStack = NSStackView()
        switcherAssignmentStack.orientation = .vertical
        switcherAssignmentStack.alignment = .leading
        switcherAssignmentStack.spacing = 4
        stack.addArrangedSubview(switcherAssignmentStack)

        return stack
    }

    private func installHotKeyMonitors() {
        installHotKeyEventHandler()
        registerHotKeys()
    }

    private func removeHotKeyMonitors() {
        hideWindowSwitcher(restoreFocus: false)
        unregisterHotKeys()

        if let hotKeyEventHandler {
            RemoveEventHandler(hotKeyEventHandler)
            self.hotKeyEventHandler = nil
        }
    }

    private func installHotKeyEventHandler() {
        guard hotKeyEventHandler == nil else {
            return
        }

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            Self.hotKeyCallback,
            1,
            &eventSpec,
            userData,
            &hotKeyEventHandler
        )

        if status != noErr {
            setStatus("Could not install global shortcut handler: \(status).", isError: true)
        }
    }

    private func registerHotKeys() {
        unregisterHotKeys()

        let previousStatus = registerHotKey(
            currentPreviousShortcut,
            id: Self.previousHotKeyID,
            storage: &previousHotKey
        )
        let nextStatus = registerHotKey(
            currentNextShortcut,
            id: Self.nextHotKeyID,
            storage: &nextHotKey
        )
        let showStatus = registerHotKey(
            currentShowShortcut,
            id: Self.showHotKeyID,
            storage: &showHotKey
        )
        let switcherStatus = registerHotKey(
            currentWindowSwitcherShortcut,
            id: Self.windowSwitcherHotKeyID,
            storage: &windowSwitcherHotKey
        )

        if previousStatus != noErr || nextStatus != noErr || showStatus != noErr || switcherStatus != noErr {
            setStatus("Could not register one or more shortcuts. Try a different key combination.", isError: true)
        }
    }

    private func unregisterHotKeys() {
        if let previousHotKey {
            UnregisterEventHotKey(previousHotKey)
            self.previousHotKey = nil
        }

        if let nextHotKey {
            UnregisterEventHotKey(nextHotKey)
            self.nextHotKey = nil
        }

        if let showHotKey {
            UnregisterEventHotKey(showHotKey)
            self.showHotKey = nil
        }

        if let windowSwitcherHotKey {
            UnregisterEventHotKey(windowSwitcherHotKey)
            self.windowSwitcherHotKey = nil
        }
    }

    private func registerHotKey(_ shortcut: KeyboardShortcut, id: UInt32, storage: inout EventHotKeyRef?) -> OSStatus {
        let hotKeyID = EventHotKeyID(signature: Self.hotKeySignature, id: id)
        return RegisterEventHotKey(
            UInt32(shortcut.keyCode),
            shortcut.carbonModifierFlags,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &storage
        )
    }

    private func handleRegisteredHotKey(id: UInt32) {
        guard !isEditingShortcut else {
            return
        }

        switch id {
        case Self.previousHotKeyID:
            cycleCollection(delta: -1)
        case Self.nextHotKeyID:
            cycleCollection(delta: 1)
        case Self.showHotKeyID:
            toggleSpaceSetsWindow()
        case Self.windowSwitcherHotKeyID:
            suppressSwitcherShortcutKeyUntil = ProcessInfo.processInfo.systemUptime + 0.2
            showOrAdvanceWindowSwitcher()
        default:
            break
        }
    }

    private var currentPreviousShortcut: KeyboardShortcut {
        settings.previousShortcut ?? .defaultPrevious
    }

    private var currentNextShortcut: KeyboardShortcut {
        settings.nextShortcut ?? .defaultNext
    }

    private var currentShowShortcut: KeyboardShortcut {
        settings.showShortcut ?? .defaultShow
    }

    private var currentWindowSwitcherShortcut: KeyboardShortcut {
        settings.windowSwitcherShortcut ?? .defaultWindowSwitcher
    }

    private var currentNativeCommandTabShortcut: KeyboardShortcut {
        settings.nativeCommandTabShortcut ?? .defaultNativeCommandTab
    }

    private var isEditingShortcut: Bool {
        window?.firstResponder === previousShortcutField ||
            window?.firstResponder === nextShortcutField ||
            window?.firstResponder === showShortcutField ||
            window?.firstResponder === windowSwitcherShortcutField ||
            window?.firstResponder === nativeCommandTabShortcutField
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        settings.configurations.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard settings.configurations.indices.contains(row),
              let tableColumn else {
            return nil
        }

        let identifier = tableColumn.identifier
        let textField = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField ?? NSTextField()
        textField.identifier = identifier
        textField.isBordered = false
        textField.drawsBackground = false
        textField.lineBreakMode = .byTruncatingTail
        textField.tag = row

        let configuration = settings.configurations[row]
        if identifier == Self.collectionNameColumnID {
            textField.stringValue = configuration.name
            textField.isEditable = true
            textField.delegate = self
            textField.toolTip = "Edit this name directly. Drag the row to reorder collections."
        } else {
            textField.stringValue = desktopSummary(for: configuration)
            textField.isEditable = false
            textField.delegate = nil
            textField.toolTip = fullDesktopSummary(for: configuration)
        }

        return textField
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isRefreshingSelection else {
            return
        }

        saveFieldsIntoSelectedConfiguration()
        let row = collectionTableView.selectedRow
        guard settings.configurations.indices.contains(row) else {
            return
        }

        settings.selectedConfigurationID = settings.configurations[row].id
        store.save(settings)
        rebuildMonitorRows()
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        let item = NSPasteboardItem()
        item.setString(String(row), forType: Self.collectionPasteboardType)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        tableView.setDropRow(row, dropOperation: .above)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let value = info.draggingPasteboard.string(forType: Self.collectionPasteboardType),
              let sourceRow = Int(value),
              settings.configurations.indices.contains(sourceRow) else {
            return false
        }

        commitEditing()
        saveFieldsIntoSelectedConfiguration()

        let movedConfiguration = settings.configurations.remove(at: sourceRow)
        var destinationRow = row
        if sourceRow < destinationRow {
            destinationRow -= 1
        }
        destinationRow = max(0, min(destinationRow, settings.configurations.count))

        settings.configurations.insert(movedConfiguration, at: destinationRow)
        settings.selectedConfigurationID = movedConfiguration.id
        store.save(settings)
        refreshAll()
        setStatus("Moved \(movedConfiguration.name).")
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else {
            return
        }

        if field.identifier == Self.collectionNameColumnID {
            renameCollection(from: field)
            return
        }

        if desktopFields.contains(where: { $0.value === field }) {
            saveFieldsIntoSelectedConfiguration()
            store.save(settings)
            reloadCollectionTable()
        }
    }

    private func refreshAll() {
        reloadCollectionTable()
        refreshShortcutFields()
        refreshSwitcherAssignmentControls()
        refreshSwitcherBlocklistControls()
        isRefreshingSelection = true
        if let selectedID = settings.selectedConfigurationID,
           let index = settings.configurations.firstIndex(where: { $0.id == selectedID }) {
            collectionTableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        } else {
            settings.selectedConfigurationID = settings.configurations.first?.id
            collectionTableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        isRefreshingSelection = false

        rebuildMonitorRows()
    }

    private func rebuildMonitorRows() {
        for subview in monitorStack.arrangedSubviews {
            monitorStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }
        desktopFields.removeAll()

        guard let configuration = selectedConfiguration else {
            return
        }

        for (index, display) in displays.enumerated() {
            let row = horizontalRow()

            let label = NSTextField(labelWithString: "\(index + 1). \(display.name)")
            label.lineBreakMode = .byTruncatingMiddle
            label.widthAnchor.constraint(equalToConstant: 360).isActive = true

            let desktopField = NSTextField(string: String(configuration.assignments[display.id] ?? index + 1))
            desktopField.alignment = .right
            desktopField.target = self
            desktopField.action = #selector(saveConfiguration(_:))
            desktopField.delegate = self
            desktopField.toolTip = "Desktop number to switch this display to when the selected collection is applied."
            desktopField.widthAnchor.constraint(equalToConstant: 64).isActive = true

            row.addArrangedSubview(label)
            row.addArrangedSubview(formLabel("Desktop"))
            row.addArrangedSubview(desktopField)

            monitorStack.addArrangedSubview(row)
            desktopFields[display.id] = desktopField
        }
    }

    private func reloadDisplays() {
        displays = NSScreen.screens.enumerated().map { index, screen in
            let fallbackName = "Display \(index + 1)"
            let name = screen.localizedName.isEmpty ? fallbackName : screen.localizedName
            return DisplayInfo(id: displayID(for: screen, fallbackIndex: index), name: name, frame: screen.frame)
        }
    }

    private func displayID(for screen: NSScreen, fallbackIndex: Int) -> String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        if let number = screen.deviceDescription[key] as? NSNumber {
            return number.stringValue
        }
        return "display-\(fallbackIndex + 1)"
    }

    private var selectedConfigurationIndex: Int? {
        guard let selectedID = settings.selectedConfigurationID else {
            return nil
        }
        return settings.configurations.firstIndex(where: { $0.id == selectedID })
    }

    private var selectedConfiguration: DesktopConfiguration? {
        guard let index = selectedConfigurationIndex else {
            return nil
        }
        return settings.configurations[index]
    }

    @objc private func showSpaceSets(_ sender: Any?) {
        showSpaceSetsWindow()
    }

    @objc private func openWindowSwitcher(_ sender: Any?) {
        showOrAdvanceWindowSwitcher()
    }

    private func toggleSpaceSetsWindow() {
        if window.isVisible && NSApp.isActive {
            window.orderOut(nil)
        } else {
            showSpaceSetsWindow()
        }
    }

    private func showSpaceSetsWindow() {
        if window == nil {
            buildWindow()
            refreshAll()
        }

        if !window.isVisible {
            window.center()
        }
        refreshSwitcherBlocklistControls()
        refreshSwitcherAssignmentControls()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showOrAdvanceWindowSwitcher() {
        if switcherPanel?.isVisible == true {
            selectSwitcherItem(offset: 1)
            return
        }

        captureSwitcherPreviousApplication()
        captureSwitcherAppOrderSnapshot()
        switcherRows = availableSwitcherCollectionRows()
        guard switcherRows.contains(where: { !$0.applications.isEmpty }) else {
            switcherPreviousApplication = nil
            switcherAppOrderSnapshot.removeAll()
            setStatus("No unblocked running apps are available for the switcher.", isError: true)
            return
        }

        selectedSwitcherCollectionIndex = selectedConfigurationIndex ?? 0
        selectedSwitcherIndex = 0
        refreshSelectedSwitcherItems()
        lastSwitcherMouseMovementTime = 0
        buildSwitcherPanelIfNeeded()
        renderSwitcherItems()
        showSwitcherPanel()
        installSwitcherKeyMonitor()
        previewSelectedSwitcherItem()
    }

    private func availableSwitcherApplications(includeBlocked: Bool = false) -> [NSRunningApplication] {
        let selectedID = selectedConfiguration?.id
        return availableSwitcherCollectionRows(includeBlocked: includeBlocked)
            .first { $0.configuration.id == selectedID }?
            .applications ?? []
    }

    private func availableSwitcherCollectionRows(includeBlocked: Bool = false) -> [SwitcherCollectionRow] {
        var runningAppsByID: [String: NSRunningApplication] = [:]
        for application in runningSwitcherApplications(includeBlocked: includeBlocked) {
            guard let id = switcherAppIdentifier(for: application) else {
                continue
            }
            if let existingApplication = runningAppsByID[id],
               sortSwitcherApplications(existingApplication, application) {
                continue
            }
            runningAppsByID[id] = application
        }

        let collectionApps = settings.switcherCollectionApps ?? [:]
        var allAssignedIDs = Set<String>()

        var rows = settings.configurations.enumerated().map { configurationIndex, configuration in
            let assignedIDs = Set((collectionApps[configuration.id.uuidString] ?? []).map(\.id))
            allAssignedIDs.formUnion(assignedIDs)

            let applications = assignedIDs
                .compactMap { runningAppsByID[$0] }
                .sorted(by: sortSwitcherApplications)

            return SwitcherCollectionRow(
                configurationIndex: configurationIndex,
                configuration: configuration,
                applications: applications
            )
        }

        let nonCollectionApplications = runningAppsByID
            .filter { !allAssignedIDs.contains($0.key) }
            .map { $0.value }
            .sorted(by: sortSwitcherApplications)

        rows.append(SwitcherCollectionRow(
            configurationIndex: settings.configurations.count,
            configuration: DesktopConfiguration(
                id: Self.nonCollectionConfigurationID,
                name: Self.nonCollectionName,
                assignments: [:]
            ),
            applications: nonCollectionApplications,
            isNonCollection: true
        ))

        return rows
    }

    private func runningSwitcherApplications(includeBlocked: Bool = false) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { application in
            application.activationPolicy == .regular &&
                !application.isTerminated &&
                application.processIdentifier != ProcessInfo.processInfo.processIdentifier &&
                (includeBlocked || !isSwitcherBlocked(application))
        }
    }

    private func sortSwitcherApplications(_ lhs: NSRunningApplication, _ rhs: NSRunningApplication) -> Bool {
        let lhsUsage = usageScore(for: lhs)
        let rhsUsage = usageScore(for: rhs)
        if lhsUsage != rhsUsage {
            return lhsUsage > rhsUsage
        }

        let lhsName = lhs.localizedName ?? lhs.bundleIdentifier ?? ""
        let rhsName = rhs.localizedName ?? rhs.bundleIdentifier ?? ""
        return lhsName.localizedCaseInsensitiveCompare(rhsName) == .orderedAscending
    }

    private func visibleSwitcherApplications(includeBlocked: Bool = false) -> [NSRunningApplication] {
        let visibleWindowPIDs = visibleApplicationProcessIDs()
        return NSWorkspace.shared.runningApplications
            .filter { application in
                application.activationPolicy == .regular &&
                    !application.isTerminated &&
                    application.processIdentifier != ProcessInfo.processInfo.processIdentifier &&
                    visibleWindowPIDs.contains(application.processIdentifier) &&
                    (includeBlocked || !isSwitcherBlocked(application))
            }
    }

    private func switcherBlocklistCandidateApplications() -> [NSRunningApplication] {
        runningSwitcherApplications(includeBlocked: true)
            .filter { !isSwitcherBlocked($0) }
            .sorted(by: sortSwitcherApplications)
    }

    private func isSwitcherBlocked(_ application: NSRunningApplication) -> Bool {
        guard let id = switcherAppIdentifier(for: application) else {
            return false
        }
        return Set(currentSwitcherBlocklist.map(\.id)).contains(id)
    }

    private var currentSwitcherBlocklist: [SwitcherBlockedApp] {
        settings.switcherBlocklist ?? []
    }

    private func switcherAppIdentifier(for application: NSRunningApplication) -> String? {
        if let bundleIdentifier = application.bundleIdentifier,
           !bundleIdentifier.isEmpty {
            return bundleIdentifier
        }

        if let executablePath = application.executableURL?.path,
           !executablePath.isEmpty {
            return executablePath
        }

        return application.localizedName
    }

    private func switcherAppName(for application: NSRunningApplication) -> String {
        application.localizedName ??
            application.bundleIdentifier ??
            application.executableURL?.lastPathComponent ??
            "Unknown App"
    }

    private func captureSwitcherPreviousApplication() {
        let currentApplication = NSWorkspace.shared.frontmostApplication
        if currentApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            switcherPreviousApplication = nil
        } else {
            switcherPreviousApplication = currentApplication
        }
    }

    private func captureSwitcherAppOrderSnapshot() {
        var applicationsByPID: [pid_t: NSRunningApplication] = [:]
        for application in NSWorkspace.shared.runningApplications {
            guard application.activationPolicy == .regular,
                  !application.isTerminated,
                  application.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                continue
            }
            applicationsByPID[application.processIdentifier] = application
        }

        switcherAppOrderSnapshot = visibleApplicationProcessIDsInFrontToBackOrder()
            .compactMap { applicationsByPID[$0] }
    }

    private func restoreSwitcherAppOrderSnapshot() {
        guard !switcherAppOrderSnapshot.isEmpty else {
            return
        }

        for application in switcherAppOrderSnapshot.reversed() where !application.isTerminated {
            application.activate(options: [])
        }
    }

    private func visibleApplicationProcessIDsInFrontToBackOrder() -> [pid_t] {
        guard let windowInfo = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var seenPIDs = Set<pid_t>()
        return windowInfo.compactMap { window in
            guard let layer = intValue(window[kCGWindowLayer as String]),
                  layer == 0,
                  let ownerPID = processIDValue(window[kCGWindowOwnerPID as String]),
                  seenPIDs.insert(ownerPID).inserted,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let width = cgFloatValue(bounds["Width"]),
                  let height = cgFloatValue(bounds["Height"]),
                  width > 32,
                  height > 32 else {
                return nil
            }

            return ownerPID
        }
    }

    @discardableResult
    private func addSwitcherApplication(_ entry: SwitcherKnownApp, toCollectionAt collectionIndex: Int) -> Bool {
        guard settings.configurations.indices.contains(collectionIndex) else {
            return false
        }

        let collectionID = settings.configurations[collectionIndex].id.uuidString
        var collectionApps = settings.switcherCollectionApps ?? [:]
        var knownByID: [String: SwitcherKnownApp] = [:]
        for knownApp in collectionApps[collectionID] ?? [] {
            knownByID[knownApp.id] = knownApp
        }

        guard knownByID[entry.id] != entry else {
            return false
        }

        knownByID[entry.id] = entry
        collectionApps[collectionID] = knownByID.values.sorted(by: sortSwitcherKnownApps)
        settings.switcherCollectionApps = collectionApps
        settings.switcherCollectionAppsAreManual = true
        return true
    }

    private func removeSwitcherApplication(id: String, fromCollectionAt collectionIndex: Int) -> SwitcherKnownApp? {
        guard settings.configurations.indices.contains(collectionIndex) else {
            return nil
        }

        let collectionID = settings.configurations[collectionIndex].id.uuidString
        var collectionApps = settings.switcherCollectionApps ?? [:]
        guard var entries = collectionApps[collectionID],
              let removedEntry = entries.first(where: { $0.id == id }) else {
            return nil
        }

        entries.removeAll { $0.id == id }
        if entries.isEmpty {
            collectionApps.removeValue(forKey: collectionID)
        } else {
            collectionApps[collectionID] = entries.sorted(by: sortSwitcherKnownApps)
        }
        settings.switcherCollectionApps = collectionApps.isEmpty ? nil : collectionApps
        settings.switcherCollectionAppsAreManual = true
        return removedEntry
    }

    private func sortSwitcherKnownApps(_ lhs: SwitcherKnownApp, _ rhs: SwitcherKnownApp) -> Bool {
        lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }

    private func visibleApplicationProcessIDs() -> Set<pid_t> {
        guard let windowInfo = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        return windowInfo.reduce(into: Set<pid_t>()) { result, window in
            guard let layer = intValue(window[kCGWindowLayer as String]),
                  layer == 0,
                  let ownerPID = processIDValue(window[kCGWindowOwnerPID as String]),
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let width = cgFloatValue(bounds["Width"]),
                  let height = cgFloatValue(bounds["Height"]),
                  width > 32,
                  height > 32 else {
                return
            }

            result.insert(ownerPID)
        }
    }

    private func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            return number.intValue
        }
        return value as? Int
    }

    private func processIDValue(_ value: Any?) -> pid_t? {
        if let number = value as? NSNumber {
            return pid_t(number.int32Value)
        }
        if let int = value as? Int {
            return pid_t(int)
        }
        return nil
    }

    private func cgFloatValue(_ value: Any?) -> CGFloat? {
        if let number = value as? NSNumber {
            return CGFloat(truncating: number)
        }
        if let double = value as? Double {
            return CGFloat(double)
        }
        if let int = value as? Int {
            return CGFloat(int)
        }
        return nil
    }

    private func usageScore(for application: NSRunningApplication) -> TimeInterval {
        guard let key = usageKey(for: application) else {
            return 0
        }
        return appUsageOrder[key] ?? 0
    }

    private func usageKey(for application: NSRunningApplication) -> String? {
        application.bundleIdentifier ?? application.executableURL?.path ?? application.localizedName
    }

    private func buildSwitcherPanelIfNeeded() {
        guard switcherPanel == nil else {
            return
        }

        let panel = SwitcherPanel(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.acceptsMouseMovedEvents = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.onScroll = { [weak self] event in
            self?.handleSwitcherScroll(event)
        }

        let overlayView = SwitcherOverlayView()
        overlayView.wantsLayer = true
        overlayView.layer?.backgroundColor = NSColor.clear.cgColor
        overlayView.onCancel = { [weak self] in
            self?.hideWindowSwitcher(restoreFocus: true)
        }
        overlayView.onScroll = { [weak self] event in
            self?.handleSwitcherScroll(event)
        }
        overlayView.onMouseMoved = { [weak self] event in
            self?.recordSwitcherMouseMovement(event)
        }
        panel.contentView = overlayView

        let effectView = NSVisualEffectView()
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = 14
        effectView.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.distribution = .fill
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 18, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false
        effectView.addSubview(stack)

        overlayView.addSubview(effectView)
        overlayView.switcherContentView = effectView

        let widthConstraint = effectView.widthAnchor.constraint(equalToConstant: 560)
        let heightConstraint = effectView.heightAnchor.constraint(equalToConstant: 124)

        NSLayoutConstraint.activate([
            effectView.centerXAnchor.constraint(equalTo: overlayView.centerXAnchor),
            effectView.centerYAnchor.constraint(equalTo: overlayView.centerYAnchor),
            widthConstraint,
            heightConstraint,
            stack.centerXAnchor.constraint(equalTo: effectView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: effectView.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: effectView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: effectView.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(greaterThanOrEqualTo: effectView.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: effectView.bottomAnchor, constant: -14)
        ])

        switcherPanel = panel
        switcherStack = stack
        switcherContainerWidthConstraint = widthConstraint
        switcherContainerHeightConstraint = heightConstraint
    }

    private func renderSwitcherItems() {
        guard let switcherStack else {
            return
        }

        for subview in switcherStack.arrangedSubviews {
            switcherStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        for displayedRow in displayedSwitcherRows() {
            switcherStack.addArrangedSubview(makeSwitcherRow(
                row: displayedRow.row,
                role: displayedRow.role
            ))
        }
    }

    private func displayedSwitcherRows() -> [(row: SwitcherCollectionRow, role: String)] {
        guard !switcherRows.isEmpty else {
            return []
        }

        let count = switcherRows.count
        let currentIndex = max(0, min(selectedSwitcherCollectionIndex, count - 1))
        var rows: [(Int, String)] = []

        if count > 1 {
            rows.append(((currentIndex - 1 + count) % count, "previous"))
        }
        rows.append((currentIndex, "current"))
        if count > 2 {
            rows.append(((currentIndex + 1) % count, "next"))
        }

        var seen = Set<Int>()
        return rows.compactMap { rowIndex, role in
            guard seen.insert(rowIndex).inserted,
                  switcherRows.indices.contains(rowIndex) else {
                return nil
            }
            return (switcherRows[rowIndex], role)
        }
    }

    private func makeSwitcherRow(row: SwitcherCollectionRow, role: String) -> NSView {
        let isCurrentRow = row.configurationIndex == selectedSwitcherCollectionIndex

        let rowStack = NSStackView()
        rowStack.orientation = .vertical
        rowStack.alignment = .centerX
        rowStack.spacing = 5
        rowStack.alphaValue = isCurrentRow ? 1 : 0.36

        let labelPrefix: String
        switch role {
        case "previous":
            labelPrefix = "Prev "
        case "next":
            labelPrefix = "Next "
        default:
            labelPrefix = ""
        }

        let title = NSTextField(labelWithString: "\(labelPrefix)\(row.configuration.name)")
        title.font = isCurrentRow ? .boldSystemFont(ofSize: 12) : .systemFont(ofSize: 11, weight: .medium)
        title.textColor = isCurrentRow ? .labelColor : .secondaryLabelColor
        rowStack.addArrangedSubview(title)

        let iconRow = NSStackView()
        iconRow.orientation = .horizontal
        iconRow.alignment = .centerY
        iconRow.distribution = .fill
        iconRow.spacing = 14
        rowStack.addArrangedSubview(iconRow)

        if row.applications.isEmpty {
            let emptyLabel = NSTextField(labelWithString: "No running apps")
            emptyLabel.font = .systemFont(ofSize: 11)
            emptyLabel.textColor = .tertiaryLabelColor
            emptyLabel.widthAnchor.constraint(equalToConstant: 180).isActive = true
            iconRow.addArrangedSubview(emptyLabel)
        } else {
            for (index, application) in row.applications.enumerated() {
                iconRow.addArrangedSubview(makeSwitcherIcon(
                    application: application,
                    index: index,
                    collectionIndex: row.configurationIndex
                ))
            }
        }

        return rowStack
    }

    private func makeSwitcherIcon(application: NSRunningApplication, index: Int, collectionIndex: Int) -> NSView {
        let tile = SwitcherIconView()
        tile.isSelected = collectionIndex == selectedSwitcherCollectionIndex && index == selectedSwitcherIndex
        tile.onClick = { [weak self] in
            self?.selectSwitcherCollection(index: collectionIndex, appIndex: index, preview: false)
            self?.activateSwitcherItem(at: index)
        }
        tile.onHover = { [weak self] in
            guard self?.shouldHonorSwitcherHover == true else {
                return
            }
            self?.selectSwitcherCollection(index: collectionIndex, appIndex: index, preview: true)
        }
        tile.onMouseMoved = { [weak self] event in
            self?.recordSwitcherMouseMovement(event)
            self?.selectSwitcherCollection(index: collectionIndex, appIndex: index, preview: true)
        }
        tile.translatesAutoresizingMaskIntoConstraints = false
        tile.widthAnchor.constraint(equalToConstant: 88).isActive = true
        tile.heightAnchor.constraint(equalToConstant: 88).isActive = true
        tile.toolTip = application.localizedName ?? application.bundleIdentifier

        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .centerX
        content.spacing = 7
        content.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(content)

        let imageView = NSImageView()
        imageView.image = application.icon
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.widthAnchor.constraint(equalToConstant: 64).isActive = true
        imageView.heightAnchor.constraint(equalToConstant: 64).isActive = true

        content.addArrangedSubview(imageView)

        NSLayoutConstraint.activate([
            content.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            content.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
        ])

        return tile
    }

    private func showSwitcherPanel() {
        guard let panel = switcherPanel else {
            return
        }

        let screen = switcherScreen()
        let screenFrame = screen.frame
        let visibleFrame = screen.visibleFrame
        let displayedRows = displayedSwitcherRows()
        let iconCount = CGFloat(max(displayedRows.map { max($0.row.applications.count, 1) }.max() ?? 1, 1))
        let width = min(max(iconCount * 102 + 56, 260), visibleFrame.width - 80)
        let height = min(max(CGFloat(displayedRows.count) * 116 + 36, 150), visibleFrame.height - 80)
        switcherContainerWidthConstraint?.constant = width
        switcherContainerHeightConstraint?.constant = height
        panel.setFrame(screenFrame, display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(panel.contentView)
    }

    private func switcherScreen() -> NSScreen {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(mouseLocation) } ??
            NSScreen.main ??
            NSScreen.screens[0]
    }

    private func installSwitcherKeyMonitor() {
        if let switcherKeyMonitor {
            NSEvent.removeMonitor(switcherKeyMonitor)
        }
        if let switcherMouseMonitor {
            NSEvent.removeMonitor(switcherMouseMonitor)
        }
        if let switcherGlobalMouseDownMonitor {
            NSEvent.removeMonitor(switcherGlobalMouseDownMonitor)
        }
        if let switcherResignActiveObserver {
            NotificationCenter.default.removeObserver(switcherResignActiveObserver)
        }

        switcherKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleSwitcherKey(event) == true ? nil : event
        }
        switcherMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        ) { [weak self] event in
            self?.recordSwitcherMouseMovement(event)
            return event
        }
        switcherGlobalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.hideWindowSwitcher(restoreFocus: false)
            }
        }
        switcherResignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: NSApp,
            queue: .main
        ) { [weak self] _ in
            guard self?.isSwitcherPreviewActivation != true else {
                return
            }
            self?.hideWindowSwitcher(restoreFocus: false)
        }
    }

    private func recordSwitcherMouseMovement(_ event: NSEvent) {
        guard switcherPanel?.isVisible == true else {
            return
        }
        lastSwitcherMouseMovementTime = event.timestamp
    }

    private var shouldHonorSwitcherHover: Bool {
        guard switcherPanel?.isVisible == true else {
            return false
        }
        return ProcessInfo.processInfo.systemUptime - lastSwitcherMouseMovementTime < 0.35
    }

    private func handleSwitcherKey(_ event: NSEvent) -> Bool {
        guard switcherPanel?.isVisible == true else {
            return false
        }

        if currentWindowSwitcherShortcut.matches(event),
           ProcessInfo.processInfo.systemUptime < suppressSwitcherShortcutKeyUntil {
            return true
        }

        switch event.keyCode {
        case 36, 76:
            activateSelectedSwitcherItem()
            return true
        case 48:
            selectSwitcherItem(offset: event.modifierFlags.contains(.shift) ? -1 : 1)
            return true
        case 124:
            selectSwitcherItem(offset: 1)
            return true
        case 123:
            selectSwitcherItem(offset: -1)
            return true
        case 125:
            selectSwitcherCollection(offset: 1)
            return true
        case 126:
            selectSwitcherCollection(offset: -1)
            return true
        case 53:
            hideWindowSwitcher(restoreFocus: true)
            return true
        default:
            return true
        }
    }

    private func handleSwitcherScroll(_ event: NSEvent) {
        guard switcherPanel?.isVisible == true else {
            return
        }

        let dominantDelta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : -event.scrollingDeltaY
        guard dominantDelta != 0 else {
            return
        }

        selectSwitcherItem(offset: dominantDelta > 0 ? 1 : -1)
    }

    private func selectSwitcherItem(offset: Int) {
        guard !switcherItems.isEmpty else {
            return
        }

        selectedSwitcherIndex = (selectedSwitcherIndex + offset + switcherItems.count) % switcherItems.count
        refreshSelectedSwitcherItems()
        renderSwitcherItems()
        previewSelectedSwitcherItem()
    }

    private func selectSwitcherItem(index: Int) {
        guard switcherItems.indices.contains(index),
              selectedSwitcherIndex != index else {
            return
        }

        selectedSwitcherIndex = index
        refreshSelectedSwitcherItems()
        renderSwitcherItems()
        previewSelectedSwitcherItem()
    }

    private func selectSwitcherCollection(offset: Int) {
        guard !switcherRows.isEmpty else {
            return
        }

        selectedSwitcherCollectionIndex = (selectedSwitcherCollectionIndex + offset + switcherRows.count) % switcherRows.count
        selectedSwitcherIndex = min(selectedSwitcherIndex, max(switcherRows[selectedSwitcherCollectionIndex].applications.count - 1, 0))
        refreshSelectedSwitcherItems()
        renderSwitcherItems()
        showSwitcherPanel()
        let didSwitchCollection = applySwitcherCollectionIfNeeded(at: selectedSwitcherCollectionIndex)
        if didSwitchCollection {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                self?.previewSelectedSwitcherItem()
            }
        } else {
            previewSelectedSwitcherItem()
        }
    }

    private func selectSwitcherCollection(index: Int, appIndex: Int, preview: Bool) {
        guard switcherRows.indices.contains(index) else {
            return
        }

        selectedSwitcherCollectionIndex = index
        selectedSwitcherIndex = min(appIndex, max(switcherRows[index].applications.count - 1, 0))
        refreshSelectedSwitcherItems()
        renderSwitcherItems()
        showSwitcherPanel()

        if preview {
            previewSelectedSwitcherItem()
        }
    }

    private func refreshSelectedSwitcherItems() {
        guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
            switcherItems = []
            selectedSwitcherIndex = 0
            return
        }

        switcherItems = switcherRows[selectedSwitcherCollectionIndex].applications
        if switcherItems.isEmpty {
            selectedSwitcherIndex = 0
        } else {
            selectedSwitcherIndex = min(selectedSwitcherIndex, switcherItems.count - 1)
        }
    }

    private func selectedSwitcherApplication() -> NSRunningApplication? {
        guard switcherItems.indices.contains(selectedSwitcherIndex) else {
            return nil
        }
        return switcherItems[selectedSwitcherIndex]
    }

    private var selectedSwitcherRowIsActiveCollection: Bool {
        guard switcherRows.indices.contains(selectedSwitcherCollectionIndex) else {
            return false
        }

        let row = switcherRows[selectedSwitcherCollectionIndex]
        return !row.isNonCollection && row.configuration.id == settings.selectedConfigurationID
    }

    private func previewSelectedSwitcherItem() {
        guard selectedSwitcherRowIsActiveCollection else {
            return
        }

        guard let application = selectedSwitcherApplication() else {
            return
        }

        if switcherPreviewedApplication?.processIdentifier == application.processIdentifier {
            return
        }

        switcherPreviewedApplication = application
        isSwitcherPreviewActivation = true
        application.activate(options: [.activateAllWindows])

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self, weak application] in
            guard let self else {
                return
            }

            defer {
                self.isSwitcherPreviewActivation = false
            }

            guard self.switcherPanel?.isVisible == true,
                  let application,
                  self.switcherPreviewedApplication?.processIdentifier == application.processIdentifier else {
                return
            }

            self.refocusSwitcherPanel()
        }
    }

    private func refocusSwitcherPanel() {
        guard let panel = switcherPanel,
              panel.isVisible else {
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(panel.contentView)
    }

    private func activateSelectedSwitcherItem() {
        guard switcherItems.indices.contains(selectedSwitcherIndex) else {
            hideWindowSwitcher(restoreFocus: true)
            return
        }

        activateSwitcherItem(at: selectedSwitcherIndex)
    }

    private func activateSwitcherItem(at index: Int) {
        guard switcherItems.indices.contains(index) else {
            hideWindowSwitcher(restoreFocus: true)
            return
        }

        selectedSwitcherIndex = index
        let application = switcherItems[selectedSwitcherIndex]
        let collectionIndex = selectedSwitcherCollectionIndex
        hideWindowSwitcher(restoreFocus: false)
        let didSwitchCollection = applySwitcherCollectionIfNeeded(at: collectionIndex)
        markApplicationUsed(application)
        let activateApplication = {
            _ = application.activate(options: [.activateAllWindows])
        }

        if didSwitchCollection {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                activateApplication()
            }
        } else {
            activateApplication()
        }
    }

    private func applySwitcherCollectionIfNeeded(at index: Int) -> Bool {
        guard switcherRows.indices.contains(index) else {
            return false
        }

        let row = switcherRows[index]
        guard !row.isNonCollection,
              settings.configurations.indices.contains(row.configurationIndex) else {
            return false
        }

        let configuration = settings.configurations[row.configurationIndex]
        guard settings.selectedConfigurationID != configuration.id else {
            return false
        }

        settings.selectedConfigurationID = configuration.id
        store.save(settings)
        refreshAll()
        apply(configuration: configuration)
        return true
    }

    private func markApplicationUsed(_ application: NSRunningApplication) {
        guard let key = usageKey(for: application) else {
            return
        }
        appUsageOrder[key] = Date().timeIntervalSinceReferenceDate
    }

    private func hideWindowSwitcher(restoreFocus: Bool = true) {
        switcherPanel?.orderOut(nil)
        isSwitcherPreviewActivation = false
        switcherPreviewedApplication = nil
        if let switcherKeyMonitor {
            NSEvent.removeMonitor(switcherKeyMonitor)
            self.switcherKeyMonitor = nil
        }
        if let switcherMouseMonitor {
            NSEvent.removeMonitor(switcherMouseMonitor)
            self.switcherMouseMonitor = nil
        }
        if let switcherGlobalMouseDownMonitor {
            NSEvent.removeMonitor(switcherGlobalMouseDownMonitor)
            self.switcherGlobalMouseDownMonitor = nil
        }
        if let switcherResignActiveObserver {
            NotificationCenter.default.removeObserver(switcherResignActiveObserver)
            self.switcherResignActiveObserver = nil
        }

        if restoreFocus {
            restoreSwitcherAppOrderSnapshot()
            if let switcherPreviousApplication,
               !switcherPreviousApplication.isTerminated {
                switcherPreviousApplication.activate(options: [])
            }
        }

        switcherPreviousApplication = nil
        switcherAppOrderSnapshot.removeAll()
    }

    private func ensureStartAtLoginEnabled() {
        guard #available(macOS 13.0, *) else {
            return
        }

        switch SMAppService.mainApp.status {
        case .enabled:
            break
        case .requiresApproval:
            setStatus("Approve SpaceSets in System Settings > General > Login Items.", isError: true)
        default:
            do {
                try SMAppService.mainApp.register()
            } catch {
                setStatus("Could not add SpaceSets to Login Items: \(error.localizedDescription)", isError: true)
            }
        }

        refreshStartAtLoginMenuItem()
    }

    @objc private func toggleStartAtLogin(_ sender: Any?) {
        guard #available(macOS 13.0, *) else {
            setStatus("Start at Login requires macOS 13 or newer.", isError: true)
            return
        }

        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
                setStatus("Removed SpaceSets from Login Items.")
            } else {
                try SMAppService.mainApp.register()
                setStatus("Added SpaceSets to Login Items.")
            }
        } catch {
            setStatus(error.localizedDescription, isError: true)
        }

        refreshStartAtLoginMenuItem()
    }

    private func refreshStartAtLoginMenuItem() {
        guard startAtLoginMenuItem != nil else {
            return
        }

        guard #available(macOS 13.0, *) else {
            startAtLoginMenuItem.title = "Start at Login Unavailable"
            startAtLoginMenuItem.isEnabled = false
            return
        }

        startAtLoginMenuItem.isEnabled = true
        switch SMAppService.mainApp.status {
        case .enabled:
            startAtLoginMenuItem.title = "Disable Start at Login"
        case .requiresApproval:
            startAtLoginMenuItem.title = "Start at Login Requires Approval"
        default:
            startAtLoginMenuItem.title = "Enable Start at Login"
        }
    }

    @objc private func refreshSwitcherBlocklistOptions(_ sender: Any?) {
        refreshSwitcherBlocklistControls()
        setStatus("Switcher app list refreshed.")
    }

    @objc private func refreshSwitcherAssignmentOptions(_ sender: Any?) {
        refreshSwitcherAssignmentControls()
        setStatus("Switcher assignment app list refreshed.")
    }

    @objc private func addSelectedSwitcherAssignedApp(_ sender: Any?) {
        guard let entry = switcherAssignmentAppPopup.selectedItem?.representedObject as? SwitcherKnownApp else {
            setStatus("No unassigned app is available to add.", isError: true)
            return
        }

        guard let collectionID = switcherAssignmentCollectionPopup.selectedItem?.representedObject as? String,
              let collectionIndex = settings.configurations.firstIndex(where: { $0.id.uuidString == collectionID }) else {
            setStatus("Choose a collection first.", isError: true)
            return
        }

        guard addSwitcherApplication(entry, toCollectionAt: collectionIndex) else {
            setStatus("\(entry.name) is already assigned to \(settings.configurations[collectionIndex].name).")
            refreshSwitcherAssignmentControls()
            return
        }

        store.save(settings)
        refreshSwitcherAssignmentControls()
        refreshVisibleSwitcherAfterAssignmentChange()
        setStatus("Added \(entry.name) to \(settings.configurations[collectionIndex].name).")
    }

    @objc private func addSelectedSwitcherBlockedApp(_ sender: Any?) {
        guard let entry = switcherBlocklistPopup.selectedItem?.representedObject as? SwitcherBlockedApp else {
            setStatus("No switcher app is available to hide.", isError: true)
            return
        }

        var blocklist = currentSwitcherBlocklist
        guard !blocklist.contains(where: { $0.id == entry.id }) else {
            refreshSwitcherBlocklistControls()
            setStatus("\(entry.name) is already hidden from the switcher.")
            return
        }

        blocklist.append(entry)
        settings.switcherBlocklist = sortedSwitcherBlocklist(blocklist)
        store.save(settings)
        refreshSwitcherBlocklistControls()
        refreshSwitcherAssignmentControls()
        refreshVisibleSwitcherAfterBlocklistChange()
        setStatus("Hidden \(entry.name) from the switcher.")
    }

    @objc private func removeSwitcherBlockedApp(_ sender: Any?) {
        guard let button = sender as? NSButton,
              let id = button.identifier?.rawValue else {
            return
        }

        let blocklist = currentSwitcherBlocklist
        guard let removedEntry = blocklist.first(where: { $0.id == id }) else {
            refreshSwitcherBlocklistControls()
            return
        }

        settings.switcherBlocklist = blocklist.filter { $0.id != id }
        store.save(settings)
        refreshSwitcherBlocklistControls()
        refreshSwitcherAssignmentControls()
        refreshVisibleSwitcherAfterBlocklistChange()
        setStatus("\(removedEntry.name) can appear in the switcher again.")
    }

    @objc private func removeSwitcherAssignedApp(_ sender: Any?) {
        guard let button = sender as? NSButton,
              let rawValue = button.identifier?.rawValue else {
            return
        }

        let parts = rawValue.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2,
              let collectionIndex = Int(parts[0]),
              settings.configurations.indices.contains(collectionIndex) else {
            refreshSwitcherAssignmentControls()
            return
        }

        let appID = String(parts[1])
        guard let removedEntry = removeSwitcherApplication(id: appID, fromCollectionAt: collectionIndex) else {
            refreshSwitcherAssignmentControls()
            return
        }

        store.save(settings)
        refreshSwitcherAssignmentControls()
        refreshVisibleSwitcherAfterAssignmentChange()
        setStatus("Removed \(removedEntry.name) from \(settings.configurations[collectionIndex].name).")
    }

    @objc private func restartSpaceSets(_ sender: Any?) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", Bundle.main.bundleURL.path]

        do {
            try process.run()
            NSApp.terminate(nil)
        } catch {
            setStatus("Could not restart SpaceSets: \(error.localizedDescription)", isError: true)
        }
    }

    private func refreshSwitcherBlocklistControls() {
        guard switcherBlocklistPopup != nil,
              switcherBlocklistAddButton != nil,
              switcherBlocklistStack != nil else {
            return
        }

        switcherBlocklistPopup.removeAllItems()
        let candidates = switcherBlocklistCandidateEntries()
        if candidates.isEmpty {
            switcherBlocklistPopup.addItem(withTitle: "No visible apps to hide")
            switcherBlocklistPopup.isEnabled = false
            switcherBlocklistAddButton.isEnabled = false
        } else {
            for (entry, application) in candidates {
                switcherBlocklistPopup.addItem(withTitle: entry.name)
                let item = switcherBlocklistPopup.lastItem
                item?.representedObject = entry
                item?.image = application.icon
            }
            switcherBlocklistPopup.isEnabled = true
            switcherBlocklistAddButton.isEnabled = true
        }

        rebuildSwitcherBlocklistRows()
    }

    private func refreshSwitcherAssignmentControls() {
        guard switcherAssignmentAppPopup != nil,
              switcherAssignmentCollectionPopup != nil,
              switcherAssignmentAddButton != nil,
              switcherAssignmentStack != nil else {
            return
        }

        switcherAssignmentAppPopup.removeAllItems()
        let candidates = switcherAssignmentCandidateEntries()
        if candidates.isEmpty {
            switcherAssignmentAppPopup.addItem(withTitle: "No unassigned running apps")
            switcherAssignmentAppPopup.isEnabled = false
        } else {
            for (entry, application) in candidates {
                switcherAssignmentAppPopup.addItem(withTitle: entry.name)
                let item = switcherAssignmentAppPopup.lastItem
                item?.representedObject = entry
                item?.image = application.icon
            }
            switcherAssignmentAppPopup.isEnabled = true
        }

        switcherAssignmentCollectionPopup.removeAllItems()
        for (index, configuration) in settings.configurations.enumerated() {
            switcherAssignmentCollectionPopup.addItem(withTitle: configuration.name)
            let item = switcherAssignmentCollectionPopup.lastItem
            item?.representedObject = configuration.id.uuidString
            if configuration.id == settings.selectedConfigurationID {
                switcherAssignmentCollectionPopup.selectItem(at: index)
            }
        }
        switcherAssignmentCollectionPopup.isEnabled = !settings.configurations.isEmpty
        switcherAssignmentAddButton.isEnabled = switcherAssignmentAppPopup.isEnabled &&
            switcherAssignmentCollectionPopup.isEnabled

        rebuildSwitcherAssignmentRows()
    }

    private func switcherAssignmentCandidateEntries() -> [(SwitcherKnownApp, NSRunningApplication)] {
        let assignedIDs = currentSwitcherAssignedApplicationIDs()
        var seenIDs = Set<String>()
        return runningSwitcherApplications()
            .sorted(by: sortSwitcherApplications)
            .compactMap { application in
                guard let id = switcherAppIdentifier(for: application),
                      !assignedIDs.contains(id),
                      seenIDs.insert(id).inserted else {
                    return nil
                }

                return (
                    SwitcherKnownApp(id: id, name: switcherAppName(for: application)),
                    application
                )
            }
    }

    private func currentSwitcherAssignedApplicationIDs() -> Set<String> {
        let validCollectionIDs = Set(settings.configurations.map { $0.id.uuidString })
        return Set((settings.switcherCollectionApps ?? [:]).flatMap { item in
            validCollectionIDs.contains(item.key) ? item.value.map(\.id) : []
        })
    }

    private func rebuildSwitcherAssignmentRows() {
        guard switcherAssignmentStack != nil else {
            return
        }

        for subview in switcherAssignmentStack.arrangedSubviews {
            switcherAssignmentStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        let collectionApps = settings.switcherCollectionApps ?? [:]
        var didAddRow = false

        for (collectionIndex, configuration) in settings.configurations.enumerated() {
            let entries = (collectionApps[configuration.id.uuidString] ?? []).sorted(by: sortSwitcherKnownApps)
            guard !entries.isEmpty else {
                continue
            }

            let collectionLabel = NSTextField(labelWithString: configuration.name)
            collectionLabel.font = .systemFont(ofSize: 12, weight: .semibold)
            collectionLabel.textColor = .secondaryLabelColor
            switcherAssignmentStack.addArrangedSubview(collectionLabel)
            didAddRow = true

            for entry in entries {
                let row = horizontalRow()

                let label = NSTextField(labelWithString: entry.name)
                label.lineBreakMode = .byTruncatingTail
                label.toolTip = entry.id
                label.widthAnchor.constraint(equalToConstant: 250).isActive = true

                let removeButton = NSButton(title: "Remove", target: self, action: #selector(removeSwitcherAssignedApp(_:)))
                removeButton.bezelStyle = .rounded
                removeButton.identifier = NSUserInterfaceItemIdentifier("\(collectionIndex)\t\(entry.id)")
                removeButton.toolTip = "Remove \(entry.name) from this switcher collection."

                row.addArrangedSubview(label)
                row.addArrangedSubview(removeButton)
                switcherAssignmentStack.addArrangedSubview(row)
            }
        }

        if !didAddRow {
            let emptyLabel = NSTextField(labelWithString: "No apps assigned. Unassigned apps appear under Non-Collection.")
            emptyLabel.textColor = .secondaryLabelColor
            emptyLabel.font = .systemFont(ofSize: 12)
            switcherAssignmentStack.addArrangedSubview(emptyLabel)
        }
    }

    private func switcherBlocklistCandidateEntries() -> [(SwitcherBlockedApp, NSRunningApplication)] {
        var seenIDs = Set<String>()
        return switcherBlocklistCandidateApplications().compactMap { application in
            guard let id = switcherAppIdentifier(for: application),
                  seenIDs.insert(id).inserted else {
                return nil
            }

            return (
                SwitcherBlockedApp(id: id, name: switcherAppName(for: application)),
                application
            )
        }
    }

    private func rebuildSwitcherBlocklistRows() {
        guard switcherBlocklistStack != nil else {
            return
        }

        for subview in switcherBlocklistStack.arrangedSubviews {
            switcherBlocklistStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        let entries = currentSwitcherBlocklist
        guard !entries.isEmpty else {
            let emptyLabel = NSTextField(labelWithString: "No hidden apps.")
            emptyLabel.textColor = .secondaryLabelColor
            emptyLabel.font = .systemFont(ofSize: 12)
            switcherBlocklistStack.addArrangedSubview(emptyLabel)
            return
        }

        for entry in entries {
            let row = horizontalRow()

            let label = NSTextField(labelWithString: entry.name)
            label.lineBreakMode = .byTruncatingTail
            label.toolTip = entry.id
            label.widthAnchor.constraint(equalToConstant: 250).isActive = true

            let removeButton = NSButton(title: "Show", target: self, action: #selector(removeSwitcherBlockedApp(_:)))
            removeButton.bezelStyle = .rounded
            removeButton.identifier = NSUserInterfaceItemIdentifier(entry.id)
            removeButton.toolTip = "Remove \(entry.name) from the switcher blocklist."

            row.addArrangedSubview(label)
            row.addArrangedSubview(removeButton)
            switcherBlocklistStack.addArrangedSubview(row)
        }
    }

    private func sortedSwitcherBlocklist(_ blocklist: [SwitcherBlockedApp]) -> [SwitcherBlockedApp] {
        blocklist.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func refreshVisibleSwitcherAfterBlocklistChange() {
        guard switcherPanel?.isVisible == true else {
            return
        }

        switcherRows = availableSwitcherCollectionRows()
        guard switcherRows.contains(where: { !$0.applications.isEmpty }) else {
            hideWindowSwitcher()
            return
        }

        selectedSwitcherCollectionIndex = min(selectedSwitcherCollectionIndex, switcherRows.count - 1)
        refreshSelectedSwitcherItems()
        guard !switcherItems.isEmpty else {
            hideWindowSwitcher()
            return
        }

        selectedSwitcherIndex = min(selectedSwitcherIndex, switcherItems.count - 1)
        renderSwitcherItems()
        showSwitcherPanel()
    }

    private func refreshVisibleSwitcherAfterAssignmentChange() {
        guard switcherPanel?.isVisible == true else {
            return
        }

        switcherRows = availableSwitcherCollectionRows()
        guard switcherRows.contains(where: { !$0.applications.isEmpty }) else {
            hideWindowSwitcher()
            return
        }

        selectedSwitcherCollectionIndex = min(selectedSwitcherCollectionIndex, switcherRows.count - 1)
        refreshSelectedSwitcherItems()
        renderSwitcherItems()
        showSwitcherPanel()
    }

    @objc private func addConfiguration(_ sender: Any?) {
        commitEditing()
        saveFieldsIntoSelectedConfiguration()
        let defaultCollectionCount = SettingsStore.defaultCollectionCount(displays: displays)
        let collectionIndex = settings.configurations.count
        let assignments: [String: Int]
        if collectionIndex < defaultCollectionCount {
            assignments = SettingsStore.defaultAssignments(
                displays: displays,
                collectionIndex: collectionIndex,
                collectionCount: defaultCollectionCount
            )
        } else {
            assignments = selectedConfiguration?.assignments ?? [:]
        }

        let configuration = DesktopConfiguration(
            id: UUID(),
            name: "Collection \(settings.configurations.count + 1)",
            assignments: assignments
        )
        settings.configurations.append(configuration)
        settings.selectedConfigurationID = configuration.id
        store.save(settings)
        refreshAll()
    }

    @objc private func removeConfiguration(_ sender: Any?) {
        commitEditing()
        guard settings.configurations.count > 1,
              let index = selectedConfigurationIndex else {
            setStatus("Keep at least one collection.")
            return
        }
        settings.configurations.remove(at: index)
        settings.selectedConfigurationID = settings.configurations.first?.id
        store.save(settings)
        refreshAll()
    }

    @objc private func refreshDisplays(_ sender: Any?) {
        commitEditing()
        saveFieldsIntoSelectedConfiguration()
        reloadDisplays()
        let collectionCount = max(settings.configurations.count, SettingsStore.defaultCollectionCount(displays: displays))
        for index in settings.configurations.indices {
            for (displayIndex, display) in displays.enumerated() {
                if settings.configurations[index].assignments[display.id] == nil {
                    settings.configurations[index].assignments[display.id] = SettingsStore.defaultDesktopNumber(
                        displayIndex: displayIndex,
                        collectionIndex: index,
                        collectionCount: collectionCount
                    )
                }
            }
        }
        store.save(settings)
        refreshAll()
        setStatus("Displays refreshed.")
    }

    @objc private func saveConfiguration(_ sender: Any?) {
        commitEditing()
        saveFieldsIntoSelectedConfiguration()
        store.save(settings)
        reloadCollectionTable()
        setStatus("Saved.")
    }

    @objc private func applyConfiguration(_ sender: Any?) {
        commitEditing()
        saveFieldsIntoSelectedConfiguration()
        store.save(settings)
        reloadCollectionTable()

        guard let configuration = selectedConfiguration else {
            setStatus("Select a collection first.", isError: true)
            return
        }

        apply(configuration: configuration)
    }

    @objc private func cyclePreviousCollection(_ sender: Any?) {
        cycleCollection(delta: -1)
    }

    @objc private func cycleNextCollection(_ sender: Any?) {
        cycleCollection(delta: 1)
    }

    private func cycleCollection(delta: Int) {
        guard !isCyclingCollection else {
            return
        }

        commitEditing()
        saveFieldsIntoSelectedConfiguration()
        guard !settings.configurations.isEmpty else {
            setStatus("Create a collection first.", isError: true)
            return
        }

        let count = settings.configurations.count
        let currentIndex = selectedConfigurationIndex ?? 0
        let nextIndex = (currentIndex + delta + count) % count
        settings.selectedConfigurationID = settings.configurations[nextIndex].id
        store.save(settings)
        refreshAll()

        isCyclingCollection = true
        defer {
            isCyclingCollection = false
        }

        apply(configuration: settings.configurations[nextIndex])
    }

    private func apply(configuration: DesktopConfiguration) {
        do {
            try SpaceSwitcher.apply(configuration: configuration, displays: displays)
            setStatus("Applied \(configuration.name): \(desktopSummary(for: configuration)).")
        } catch {
            setStatus(error.localizedDescription, isError: true)
        }
    }

    private func setShortcut(_ shortcut: KeyboardShortcut, forPrevious: Bool) -> Bool {
        if forPrevious && activeShortcuts(excluding: currentPreviousShortcut).contains(shortcut) {
            refreshShortcutFields()
            setStatus("Each shortcut must use a different key combination.", isError: true)
            return false
        }

        if !forPrevious && activeShortcuts(excluding: currentNextShortcut).contains(shortcut) {
            refreshShortcutFields()
            setStatus("Each shortcut must use a different key combination.", isError: true)
            return false
        }

        if forPrevious {
            settings.previousShortcut = shortcut
            setStatus("Previous shortcut set to \(shortcut.displayName).")
        } else {
            settings.nextShortcut = shortcut
            setStatus("Next shortcut set to \(shortcut.displayName).")
        }

        store.save(settings)
        return true
    }

    private func setShowShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        guard !activeShortcuts(excluding: currentShowShortcut).contains(shortcut) else {
            refreshShortcutFields()
            setStatus("Each shortcut must use a different key combination.", isError: true)
            return false
        }

        settings.showShortcut = shortcut
        store.save(settings)
        setStatus("Show App shortcut set to \(shortcut.displayName).")
        return true
    }

    private func setWindowSwitcherShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        guard !activeShortcuts(excluding: currentWindowSwitcherShortcut).contains(shortcut) else {
            refreshShortcutFields()
            setStatus("Each active shortcut must use a different key combination.", isError: true)
            return false
        }

        settings.windowSwitcherShortcut = shortcut
        store.save(settings)
        setStatus("Window Switcher shortcut set to \(shortcut.displayName).")
        return true
    }

    private func setNativeCommandTabShortcut(_ shortcut: KeyboardShortcut) -> Bool {
        settings.nativeCommandTabShortcut = shortcut
        store.save(settings)
        setStatus("Old Cmd+Tab shortcut saved as \(shortcut.displayName). It is not active yet.")
        return true
    }

    private func activeShortcuts(excluding excludedShortcut: KeyboardShortcut) -> [KeyboardShortcut] {
        [
            currentPreviousShortcut,
            currentNextShortcut,
            currentShowShortcut,
            currentWindowSwitcherShortcut
        ].filter { $0 != excludedShortcut }
    }

    private func refreshShortcutFields() {
        previousShortcutField.setShortcut(currentPreviousShortcut)
        nextShortcutField.setShortcut(currentNextShortcut)
        showShortcutField.setShortcut(currentShowShortcut)
        windowSwitcherShortcutField.setShortcut(currentWindowSwitcherShortcut)
        nativeCommandTabShortcutField.setShortcut(currentNativeCommandTabShortcut)
    }

    private func reloadCollectionTable() {
        collectionTableView.reloadData()
    }

    private func renameCollection(from field: NSTextField) {
        let row = field.tag
        guard settings.configurations.indices.contains(row) else {
            reloadCollectionTable()
            return
        }

        let trimmedName = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            reloadCollectionTable()
            setStatus("Collection names cannot be empty.", isError: true)
            return
        }

        settings.configurations[row].name = trimmedName
        settings.selectedConfigurationID = settings.configurations[row].id
        store.save(settings)
        reloadCollectionTable()
        setStatus("Renamed collection.")
    }

    private func commitEditing() {
        window?.makeFirstResponder(nil)
    }

    private func saveFieldsIntoSelectedConfiguration() {
        guard let index = selectedConfigurationIndex else {
            return
        }

        for (displayID, field) in desktopFields {
            if let value = Int(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) {
                settings.configurations[index].assignments[displayID] = value
            }
        }
    }

    private func desktopSummary(for configuration: DesktopConfiguration) -> String {
        displays
            .compactMap { configuration.assignments[$0.id] }
            .map(String.init)
            .joined(separator: "+")
    }

    private func fullDesktopSummary(for configuration: DesktopConfiguration) -> String {
        displays
            .map { display in
                let desktopNumber = configuration.assignments[display.id] ?? 1
                return "\(display.name): Desktop \(desktopNumber)"
            }
            .joined(separator: "\n")
    }

    private func setStatus(_ message: String, isError: Bool = false) {
        statusLabel.stringValue = message
        statusLabel.textColor = isError ? .systemRed : .secondaryLabelColor
    }

    private func sectionTitle(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .boldSystemFont(ofSize: 15)
        return label
    }

    private func formLabel(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 96).isActive = true
        return label
    }

    private func horizontalRow() -> NSStackView {
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func shortcutField() -> ShortcutField {
        let field = ShortcutField(frame: .zero)
        field.widthAnchor.constraint(equalToConstant: 190).isActive = true
        return field
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
