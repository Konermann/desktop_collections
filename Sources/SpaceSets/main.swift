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
        for index in settings.configurations.indices {
            for (displayIndex, display) in displays.enumerated() {
                if settings.configurations[index].assignments[display.id] == nil {
                    settings.configurations[index].assignments[display.id] = displayIndex + 1
                }
            }
        }

        if settings.selectedConfigurationID == nil ||
            !settings.configurations.contains(where: { $0.id == settings.selectedConfigurationID }) {
            settings.selectedConfigurationID = settings.configurations.first?.id
        }
    }

    static func defaultConfigurations(displays: [DisplayInfo]) -> [DesktopConfiguration] {
        let count = max(displays.count, 1)
        let a = DesktopConfiguration(
            id: UUID(),
            name: "Configuration A",
            assignments: Dictionary(uniqueKeysWithValues: displays.enumerated().map { index, display in
                (display.id, index + 1)
            })
        )
        let b = DesktopConfiguration(
            id: UUID(),
            name: "Configuration B",
            assignments: Dictionary(uniqueKeysWithValues: displays.enumerated().map { index, display in
                (display.id, count + index + 1)
            })
        )
        return [a, b]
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

    static func apply(configuration: DesktopConfiguration, displays: [DisplayInfo]) throws {
        guard !displays.isEmpty else {
            throw SpaceSetsError.message("No displays were detected.")
        }

        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        guard AXIsProcessTrustedWithOptions(options) else {
            throw SpaceSetsError.message("Grant Accessibility access to SpaceSets, then try Apply again.")
        }

        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw SpaceSetsError.message("Could not create a keyboard event source.")
        }

        let originalMouseLocation = CGEvent(source: source)?.location
        let desktopFrame = displays.map(\.frame).reduce(NSRect.null) { partial, frame in
            partial.union(frame)
        }

        for display in displays {
            let desktopNumber = configuration.assignments[display.id] ?? 1
            guard let keyCode = keyCodes[desktopNumber] else {
                throw SpaceSetsError.message("Desktop \(desktopNumber) cannot be applied with the built-in shortcut method. Use desktops 1 through 9.")
            }

            CGWarpMouseCursorPosition(quartzPoint(for: display.frame, in: desktopFrame))
            usleep(150_000)
            postControlKey(keyCode, source: source)
            usleep(350_000)
        }

        if let originalMouseLocation {
            CGWarpMouseCursorPosition(originalMouseLocation)
        }
    }

    private static func quartzPoint(for frame: NSRect, in desktopFrame: NSRect) -> CGPoint {
        CGPoint(
            x: frame.midX,
            y: desktopFrame.maxY - frame.midY
        )
    }

    private static func postControlKey(_ keyCode: CGKeyCode, source: CGEventSource) {
        let flags: CGEventFlags = .maskControl
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        keyDown?.flags = flags
        keyDown?.post(tap: .cghidEventTap)

        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        keyUp?.flags = flags
        keyUp?.post(tap: .cghidEventTap)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = SettingsStore()
    private var settings = AppSettings(selectedConfigurationID: nil, configurations: [])
    private var displays: [DisplayInfo] = []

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
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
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

        stack.addArrangedSubview(sectionTitle("Desktop Sets"))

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

        let applyButton = NSButton(title: "Apply", target: self, action: #selector(applyConfiguration(_:)))
        applyButton.bezelStyle = .rounded
        applyButton.keyEquivalent = "\r"

        actions.addArrangedSubview(saveButton)
        actions.addArrangedSubview(applyButton)
        stack.addArrangedSubview(actions)
        stack.widthAnchor.constraint(greaterThanOrEqualToConstant: 620).isActive = true
        return stack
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
        let nextLetter = Character(UnicodeScalar(65 + min(settings.configurations.count, 25))!)
        let offset = max(displays.count, 1) * settings.configurations.count
        let configuration = DesktopConfiguration(
            id: UUID(),
            name: "Configuration \(nextLetter)",
            assignments: Dictionary(uniqueKeysWithValues: displays.enumerated().map { index, display in
                (display.id, offset + index + 1)
            })
        )
        settings.configurations.append(configuration)
        settings.selectedConfigurationID = configuration.id
        store.save(settings)
        refreshAll()
    }

    @objc private func removeConfiguration(_ sender: Any?) {
        guard settings.configurations.count > 1,
              let index = selectedConfigurationIndex else {
            setStatus("Keep at least one configuration.")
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
        for index in settings.configurations.indices {
            for (displayIndex, display) in displays.enumerated() {
                if settings.configurations[index].assignments[display.id] == nil {
                    settings.configurations[index].assignments[display.id] = displayIndex + 1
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
            setStatus("Select a configuration first.", isError: true)
            return
        }

        do {
            try SpaceSwitcher.apply(configuration: configuration, displays: displays)
            setStatus("Applied \(configuration.name).")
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
