import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

struct DesktopConfiguration: Codable, Equatable {
    var id: UUID
    var name: String
    var assignments: [String: Int]
}

struct AppSettings: Codable {
    var selectedConfigurationID: UUID?
    var configurations: [DesktopConfiguration]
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
            return settings
        }

        var settings = AppSettings(
            selectedConfigurationID: nil,
            configurations: Self.defaultConfigurations(displays: displays)
        )
        settings.selectedConfigurationID = settings.configurations.first?.id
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
        guard settings.configurations.count == 2,
              settings.configurations[0].name == "Configuration A",
              settings.configurations[1].name == "Configuration B",
              isLegacyDefaultConfiguration(settings, displays: displays) else {
            return
        }

        settings.configurations = Self.defaultConfigurations(displays: displays)
        settings.selectedConfigurationID = settings.configurations.first?.id
    }

    private func isLegacyDefaultConfiguration(_ settings: AppSettings, displays: [DisplayInfo]) -> Bool {
        let displayCount = max(displays.count, 1)
        for (displayIndex, display) in displays.enumerated() {
            guard settings.configurations[0].assignments[display.id] == displayIndex + 1,
                  settings.configurations[1].assignments[display.id] == displayCount + displayIndex + 1 else {
                return false
            }
        }
        return true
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

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = SettingsStore()
    private var settings = AppSettings(selectedConfigurationID: nil, configurations: [])
    private var displays: [DisplayInfo] = []
    private var globalHotKeyMonitor: Any?
    private var localHotKeyMonitor: Any?
    private var isCyclingCollection = false

    private var window: NSWindow!
    private var configurationPopup: NSPopUpButton!
    private var monitorStack: NSStackView!
    private var statusLabel: NSTextField!
    private var desktopFields: [String: NSTextField] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        buildMenu()
        reloadDisplays()
        settings = store.load(displays: displays)
        buildWindow()
        refreshAll()
        installHotKeyMonitors()
        SpaceSwitcher.requestAccessibilityPrompt()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeHotKeyMonitors()
    }

    private func buildMenu() {
        let menu = NSMenu()
        let appMenuItem = NSMenuItem()
        menu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit SpaceSets", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        NSApp.mainMenu = menu
    }

    private func buildWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 420),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "SpaceSets"
        window.minSize = NSSize(width: 680, height: 320)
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

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeConfigurationSection() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        stack.addArrangedSubview(sectionTitle("Desktop Collections"))

        let controls = NSStackView()
        controls.orientation = .horizontal
        controls.alignment = .centerY
        controls.spacing = 8

        configurationPopup = NSPopUpButton()
        configurationPopup.target = self
        configurationPopup.action = #selector(configurationChanged(_:))
        configurationPopup.widthAnchor.constraint(equalToConstant: 240).isActive = true

        let addButton = NSButton(title: "+", target: self, action: #selector(addConfiguration(_:)))
        addButton.bezelStyle = .rounded
        addButton.widthAnchor.constraint(equalToConstant: 32).isActive = true

        let removeButton = NSButton(title: "-", target: self, action: #selector(removeConfiguration(_:)))
        removeButton.bezelStyle = .rounded
        removeButton.widthAnchor.constraint(equalToConstant: 32).isActive = true

        let refreshButton = NSButton(title: "Refresh Displays", target: self, action: #selector(refreshDisplays(_:)))
        refreshButton.bezelStyle = .rounded

        controls.addArrangedSubview(configurationPopup)
        controls.addArrangedSubview(addButton)
        controls.addArrangedSubview(removeButton)
        controls.addArrangedSubview(refreshButton)
        stack.addArrangedSubview(controls)

        monitorStack = NSStackView()
        monitorStack.orientation = .vertical
        monitorStack.alignment = .leading
        monitorStack.spacing = 7
        stack.addArrangedSubview(monitorStack)

        let actions = NSStackView()
        actions.orientation = .horizontal
        actions.alignment = .centerY
        actions.spacing = 8

        let saveButton = NSButton(title: "Save", target: self, action: #selector(saveConfiguration(_:)))
        saveButton.bezelStyle = .rounded

        let previousButton = NSButton(title: "Previous", target: self, action: #selector(cyclePreviousCollection(_:)))
        previousButton.bezelStyle = .rounded
        previousButton.toolTip = "Control+Option+Left"

        let applyButton = NSButton(title: "Apply", target: self, action: #selector(applyConfiguration(_:)))
        applyButton.bezelStyle = .rounded
        applyButton.keyEquivalent = "\r"

        let nextButton = NSButton(title: "Next", target: self, action: #selector(cycleNextCollection(_:)))
        nextButton.bezelStyle = .rounded
        nextButton.toolTip = "Control+Option+Right"

        actions.addArrangedSubview(saveButton)
        actions.addArrangedSubview(previousButton)
        actions.addArrangedSubview(applyButton)
        actions.addArrangedSubview(nextButton)
        stack.addArrangedSubview(actions)
        stack.widthAnchor.constraint(greaterThanOrEqualToConstant: 620).isActive = true
        return stack
    }

    private func installHotKeyMonitors() {
        globalHotKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            DispatchQueue.main.async {
                _ = self?.handleCycleHotKey(event)
            }
        }

        localHotKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard self?.handleCycleHotKey(event) == true else {
                return event
            }
            return nil
        }
    }

    private func removeHotKeyMonitors() {
        if let globalHotKeyMonitor {
            NSEvent.removeMonitor(globalHotKeyMonitor)
            self.globalHotKeyMonitor = nil
        }

        if let localHotKeyMonitor {
            NSEvent.removeMonitor(localHotKeyMonitor)
            self.localHotKeyMonitor = nil
        }
    }

    @discardableResult
    private func handleCycleHotKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers.contains(.control),
              modifiers.contains(.option),
              !modifiers.contains(.command),
              !modifiers.contains(.shift) else {
            return false
        }

        switch event.keyCode {
        case 123:
            cycleCollection(delta: -1)
            return true
        case 124:
            cycleCollection(delta: 1)
            return true
        default:
            return false
        }
    }

    private func refreshAll() {
        configurationPopup.removeAllItems()
        for configuration in settings.configurations {
            configurationPopup.addItem(withTitle: configuration.name)
        }

        if let selectedID = settings.selectedConfigurationID,
           let index = settings.configurations.firstIndex(where: { $0.id == selectedID }) {
            configurationPopup.selectItem(at: index)
        } else {
            configurationPopup.selectItem(at: 0)
            settings.selectedConfigurationID = settings.configurations.first?.id
        }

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

    @objc private func configurationChanged(_ sender: NSPopUpButton) {
        saveFieldsIntoSelectedConfiguration()
        let index = sender.indexOfSelectedItem
        guard settings.configurations.indices.contains(index) else {
            return
        }
        settings.selectedConfigurationID = settings.configurations[index].id
        store.save(settings)
        rebuildMonitorRows()
    }

    @objc private func addConfiguration(_ sender: Any?) {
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
        rebuildMonitorRows()
        setStatus("Displays refreshed.")
    }

    @objc private func saveConfiguration(_ sender: Any?) {
        saveFieldsIntoSelectedConfiguration()
        store.save(settings)
        setStatus("Saved.")
    }

    @objc private func applyConfiguration(_ sender: Any?) {
        saveFieldsIntoSelectedConfiguration()
        store.save(settings)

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
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
