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
            normalize(&settings, displays: displays)
            ensureShortcuts(&settings)
            return settings
        }

        var settings = AppSettings(
            selectedConfigurationID: nil,
            configurations: Self.defaultConfigurations(displays: displays)
        )
        settings.selectedConfigurationID = settings.configurations.first?.id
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

final class AppDelegate: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private static let collectionPasteboardType = NSPasteboard.PasteboardType("local.spacesets.collection-row")
    private static let collectionNameColumnID = NSUserInterfaceItemIdentifier("collection-name")
    private static let collectionDesktopsColumnID = NSUserInterfaceItemIdentifier("collection-desktops")
    private static let hotKeySignature: OSType = 0x53505354
    private static let previousHotKeyID: UInt32 = 1
    private static let nextHotKeyID: UInt32 = 2
    private static let showHotKeyID: UInt32 = 3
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
    private var isCyclingCollection = false
    private var isRefreshingSelection = false

    private var window: NSWindow!
    private var statusItem: NSStatusItem!
    private var startAtLoginMenuItem: NSMenuItem!
    private var collectionTableView: NSTableView!
    private var monitorStack: NSStackView!
    private var previousShortcutField: ShortcutField!
    private var nextShortcutField: ShortcutField!
    private var showShortcutField: ShortcutField!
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
        ensureStartAtLoginEnabled()
        SpaceSwitcher.requestAccessibilityPrompt()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeHotKeyMonitors()
    }

    private func buildMenu() {
        let menu = NSMenu()
        let appMenuItem = NSMenuItem()
        menu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Show SpaceSets", action: #selector(showSpaceSets(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "Quit SpaceSets", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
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
        menu.addItem(menuItem("Previous Collection", action: #selector(cyclePreviousCollection(_:))))
        menu.addItem(menuItem("Next Collection", action: #selector(cycleNextCollection(_:))))
        menu.addItem(NSMenuItem.separator())

        startAtLoginMenuItem = menuItem("Start at Login", action: #selector(toggleStartAtLogin(_:)))
        menu.addItem(startAtLoginMenuItem)
        menu.addItem(NSMenuItem.separator())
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

    private func buildWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 940, height: 560),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "SpaceSets"
        window.minSize = NSSize(width: 820, height: 460)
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

        stack.widthAnchor.constraint(greaterThanOrEqualToConstant: 860).isActive = true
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

        return stack
    }

    private func installHotKeyMonitors() {
        installHotKeyEventHandler()
        registerHotKeys()
    }

    private func removeHotKeyMonitors() {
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

        if previousStatus != noErr || nextStatus != noErr || showStatus != noErr {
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

    private var isEditingShortcut: Bool {
        window?.firstResponder === previousShortcutField ||
            window?.firstResponder === nextShortcutField ||
            window?.firstResponder === showShortcutField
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
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
        if forPrevious && (shortcut == currentNextShortcut || shortcut == currentShowShortcut) {
            refreshShortcutFields()
            setStatus("Each shortcut must use a different key combination.", isError: true)
            return false
        }

        if !forPrevious && (shortcut == currentPreviousShortcut || shortcut == currentShowShortcut) {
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
        guard shortcut != currentPreviousShortcut,
              shortcut != currentNextShortcut else {
            refreshShortcutFields()
            setStatus("Each shortcut must use a different key combination.", isError: true)
            return false
        }

        settings.showShortcut = shortcut
        store.save(settings)
        setStatus("Show App shortcut set to \(shortcut.displayName).")
        return true
    }

    private func refreshShortcutFields() {
        previousShortcutField.setShortcut(currentPreviousShortcut)
        nextShortcutField.setShortcut(currentNextShortcut)
        showShortcutField.setShortcut(currentShowShortcut)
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
        label.widthAnchor.constraint(equalToConstant: 76).isActive = true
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
