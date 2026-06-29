import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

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

extension String {
    var nonEmptyTrimmed: String? {
        let value = trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

enum ArgumentParser {
    static func parse(_ rawValue: String) throws -> [String] {
        let rawValue = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawValue.isEmpty else {
            return []
        }

        var arguments: [String] = []
        var current = ""
        var quote: Character?
        var escaping = false

        for character in rawValue {
            if escaping {
                current.append(character)
                escaping = false
                continue
            }

            if character == "\\" {
                escaping = true
                continue
            }

            if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                } else {
                    current.append(character)
                }
                continue
            }

            if character == "\"" || character == "'" {
                quote = character
                continue
            }

            if character.isWhitespace {
                if !current.isEmpty {
                    arguments.append(current)
                    current = ""
                }
                continue
            }

            current.append(character)
        }

        if escaping {
            current.append("\\")
        }

        if quote != nil {
            throw SpaceSetsError.message("The launch arguments have an unterminated quote.")
        }

        if !current.isEmpty {
            arguments.append(current)
        }

        return arguments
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

enum VariantCreator {
    enum LaunchMode: String {
        case dockShortcut
        case systemLaunch
    }

    static func wrappersDirectory() throws -> URL {
        let base = FileManager.default
            .urls(for: .applicationDirectory, in: .userDomainMask)
            .first ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        let url = base.appendingPathComponent("SpaceSets Wrappers", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func createVariant(sourceApp: URL, name: String, bundleID: String, arguments: [String], launchMode: LaunchMode, launcherURL: URL) throws -> URL {
        switch launchMode {
        case .dockShortcut:
            try createDockShortcutVariant(
                sourceApp: sourceApp,
                name: name,
                bundleID: bundleID,
                arguments: arguments,
                launcherURL: launcherURL
            )
        case .systemLaunch:
            try createSystemLaunchVariant(
                sourceApp: sourceApp,
                name: name,
                bundleID: bundleID,
                arguments: arguments,
                launcherURL: launcherURL
            )
        }
    }

    private static func createDockShortcutVariant(sourceApp: URL, name: String, bundleID: String, arguments: [String], launcherURL: URL) throws -> URL {
        let destination = try uniqueDestination(in: wrappersDirectory(), name: name)
        let contentsURL = destination.appendingPathComponent("Contents", isDirectory: true)
        let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)

        try FileManager.default.createDirectory(at: macOSURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

        let sourceInfo = try readInfoPlist(sourceApp: sourceApp)
        guard let originalExecutable = sourceInfo["CFBundleExecutable"] as? String,
              !originalExecutable.isEmpty else {
            throw SpaceSetsError.message("\(sourceApp.lastPathComponent) does not declare a CFBundleExecutable.")
        }

        try linkBundleContents(
            sourceApp: sourceApp,
            contentsURL: contentsURL,
            macOSURL: macOSURL,
            resourcesURL: resourcesURL,
            originalExecutable: originalExecutable,
            usesLauncher: true
        )

        let sourceBundleID = sourceInfo["CFBundleIdentifier"] as? String ?? ""
        var info = sourceInfo
        info["CFBundleIdentifier"] = bundleID
        info["CFBundleName"] = name
        info["CFBundleDisplayName"] = name
        info["CFBundleExecutable"] = originalExecutable
        info["LSMultipleInstancesProhibited"] = false
        info["SpaceSetsLaunchMode"] = LaunchMode.dockShortcut.rawValue
        info["SpaceSetsSourceApp"] = sourceApp.path
        info["SpaceSetsSourceBundleIdentifier"] = sourceBundleID
        info["SpaceSetsOriginalExecutable"] = originalExecutable

        let environment = defaultEnvironment(sourceBundleID: sourceBundleID)
        if !environment.isEmpty {
            var launchEnvironment = stringDictionary(from: info["LSEnvironment"])
            for (key, value) in environment {
                launchEnvironment[key] = value
            }
            info["LSEnvironment"] = launchEnvironment
        }

        let infoURL = contentsURL.appendingPathComponent("Info.plist")
        let newInfoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try newInfoData.write(to: infoURL, options: .atomic)

        let launchConfig = launchConfigDictionary(
            sourceApp: sourceApp,
            sourceBundleID: sourceBundleID,
            mode: .dockShortcut,
            arguments: arguments,
            environment: environment,
            linkedExecutable: linkedExecutableName(for: originalExecutable)
        )
        try writeLaunchConfig(launchConfig, resourcesURL: resourcesURL)

        let launcherDestination = macOSURL.appendingPathComponent(originalExecutable)
        try FileManager.default.copyItem(at: launcherURL, to: launcherDestination)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: 0o755)],
            ofItemAtPath: launcherDestination.path
        )

        return destination
    }

    private static func createSystemLaunchVariant(sourceApp: URL, name: String, bundleID: String, arguments: [String], launcherURL: URL) throws -> URL {
        let destination = try uniqueDestination(in: wrappersDirectory(), name: name)
        let contentsURL = destination.appendingPathComponent("Contents", isDirectory: true)
        let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)

        try FileManager.default.createDirectory(at: macOSURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

        let sourceInfo = try readInfoPlist(sourceApp: sourceApp)
        let sourceBundleID = sourceInfo["CFBundleIdentifier"] as? String ?? ""

        let launcherName = "SpaceSetsLauncher"
        let launcherDestination = macOSURL.appendingPathComponent(launcherName)
        try FileManager.default.copyItem(at: launcherURL, to: launcherDestination)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: 0o755)],
            ofItemAtPath: launcherDestination.path
        )

        var info: [String: Any] = [
            "CFBundleDevelopmentRegion": sourceInfo["CFBundleDevelopmentRegion"] as? String ?? "en",
            "CFBundleExecutable": launcherName,
            "CFBundleIdentifier": bundleID,
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName": name,
            "CFBundleDisplayName": name,
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "0.1.0",
            "CFBundleVersion": "1",
            "LSMinimumSystemVersion": "13.0",
            "NSHighResolutionCapable": true,
            "SpaceSetsLaunchMode": LaunchMode.systemLaunch.rawValue,
            "SpaceSetsSourceApp": sourceApp.path,
            "SpaceSetsSourceBundleIdentifier": sourceBundleID
        ]

        if let iconName = try copyIconIfPossible(sourceInfo: sourceInfo, sourceApp: sourceApp, resourcesURL: resourcesURL) {
            info["CFBundleIconFile"] = iconName
        }

        let infoURL = contentsURL.appendingPathComponent("Info.plist")
        let newInfoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try newInfoData.write(to: infoURL, options: .atomic)

        let launchConfig = launchConfigDictionary(
            sourceApp: sourceApp,
            sourceBundleID: sourceBundleID,
            mode: .systemLaunch,
            arguments: arguments,
            environment: [:],
            linkedExecutable: nil
        )
        try writeLaunchConfig(launchConfig, resourcesURL: resourcesURL)

        try run("/usr/bin/codesign", arguments: ["--force", "--sign", "-", destination.path])
        return destination
    }

    private static func uniqueDestination(in directory: URL, name: String) throws -> URL {
        let fileName = sanitizedFileName(name).nonEmptyTrimmed ?? "App Variant"
        var candidate = directory.appendingPathComponent(fileName).appendingPathExtension("app")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(fileName) \(counter)").appendingPathExtension("app")
            counter += 1
        }
        return candidate
    }

    private static func run(_ executable: String, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let output = Pipe()
        process.standardOutput = output
        process.standardError = output

        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?.nonEmptyTrimmed ?? "\(executable) failed."
            throw SpaceSetsError.message(message)
        }
    }

    private static func sanitizedFileName(_ value: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:")
        let scalars = value.unicodeScalars.map { scalar -> Character in
            invalid.contains(scalar) ? "-" : Character(scalar)
        }
        return String(scalars)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func readInfoPlist(sourceApp: URL) throws -> [String: Any] {
        let sourceInfoURL = sourceApp
            .appendingPathComponent("Contents")
            .appendingPathComponent("Info.plist")
        let sourceInfoData = try Data(contentsOf: sourceInfoURL)
        var format = PropertyListSerialization.PropertyListFormat.xml
        guard let sourceInfo = try PropertyListSerialization.propertyList(from: sourceInfoData, options: [.mutableContainersAndLeaves], format: &format) as? [String: Any] else {
            throw SpaceSetsError.message("Could not read Info.plist from \(sourceApp.lastPathComponent).")
        }
        return sourceInfo
    }

    private static func linkBundleContents(sourceApp: URL, contentsURL: URL, macOSURL: URL, resourcesURL: URL, originalExecutable: String, usesLauncher: Bool) throws {
        let sourceContentsURL = sourceApp.appendingPathComponent("Contents", isDirectory: true)
        let children = try FileManager.default.contentsOfDirectory(
            at: sourceContentsURL,
            includingPropertiesForKeys: nil,
            options: []
        )

        for child in children {
            switch child.lastPathComponent {
            case "Info.plist", "_CodeSignature", "CodeResources":
                continue
            case "MacOS":
                try linkMacOSContents(
                    from: child,
                    to: macOSURL,
                    originalExecutable: originalExecutable,
                    usesLauncher: usesLauncher
                )
            case "Resources":
                try linkResources(from: child, to: resourcesURL)
            default:
                let destination = contentsURL.appendingPathComponent(child.lastPathComponent)
                try FileManager.default.createSymbolicLink(atPath: destination.path, withDestinationPath: child.path)
            }
        }
    }

    private static func linkMacOSContents(from sourceMacOSURL: URL, to macOSURL: URL, originalExecutable: String, usesLauncher: Bool) throws {
        let children = try FileManager.default.contentsOfDirectory(
            at: sourceMacOSURL,
            includingPropertiesForKeys: nil,
            options: []
        )

        for child in children {
            let name = child.lastPathComponent
            if name == originalExecutable && usesLauncher {
                let linkedExecutableURL = macOSURL.appendingPathComponent(linkedExecutableName(for: originalExecutable))
                try FileManager.default.createSymbolicLink(atPath: linkedExecutableURL.path, withDestinationPath: child.path)
            } else {
                let destination = macOSURL.appendingPathComponent(name)
                try FileManager.default.createSymbolicLink(atPath: destination.path, withDestinationPath: child.path)
            }
        }
    }

    private static func linkResources(from sourceResourcesURL: URL, to resourcesURL: URL) throws {
        let children = try FileManager.default.contentsOfDirectory(
            at: sourceResourcesURL,
            includingPropertiesForKeys: nil,
            options: []
        )

        for child in children where child.lastPathComponent != "SpaceSetsLaunch.plist" {
            let destination = resourcesURL.appendingPathComponent(child.lastPathComponent)
            try FileManager.default.createSymbolicLink(atPath: destination.path, withDestinationPath: child.path)
        }
    }

    private static func launchConfigDictionary(sourceApp: URL, sourceBundleID: String, mode: LaunchMode, arguments: [String], environment: [String: String], linkedExecutable: String?) -> [String: Any] {
        var launchConfig: [String: Any] = [
            "LaunchMode": mode.rawValue,
            "SourceAppPath": sourceApp.path,
            "SourceBundleIdentifier": sourceBundleID,
            "Arguments": arguments
        ]
        if !environment.isEmpty {
            launchConfig["Environment"] = environment
        }
        if let linkedExecutable {
            launchConfig["LinkedExecutable"] = linkedExecutable
        }
        return launchConfig
    }

    private static func writeLaunchConfig(_ launchConfig: [String: Any], resourcesURL: URL) throws {
        let launchConfigData = try PropertyListSerialization.data(fromPropertyList: launchConfig, format: .xml, options: 0)
        try launchConfigData.write(to: resourcesURL.appendingPathComponent("SpaceSetsLaunch.plist"), options: .atomic)
    }

    private static func linkedExecutableName(for originalExecutable: String) -> String {
        ".SpaceSetsOriginal-\(originalExecutable)"
    }

    private static func defaultEnvironment(sourceBundleID: String) -> [String: String] {
        let normalizedBundleID = sourceBundleID.lowercased()
        if normalizedBundleID.contains("mozilla.firefox") {
            return ["MOZ_LEGACY_PROFILES": "1"]
        }
        return [:]
    }

    private static func stringDictionary(from value: Any?) -> [String: String] {
        guard let dictionary = value as? [String: Any] else {
            return [:]
        }
        return dictionary.reduce(into: [:]) { result, item in
            if let stringValue = item.value as? String {
                result[item.key] = stringValue
            }
        }
    }

    private static func copyIconIfPossible(sourceInfo: [String: Any], sourceApp: URL, resourcesURL: URL) throws -> String? {
        guard let rawIconName = sourceInfo["CFBundleIconFile"] as? String,
              let sourceIconURL = iconURL(named: rawIconName, in: sourceApp) else {
            return nil
        }

        let iconFileName = sourceIconURL.lastPathComponent
        try FileManager.default.copyItem(at: sourceIconURL, to: resourcesURL.appendingPathComponent(iconFileName))
        return iconFileName
    }

    private static func iconURL(named rawIconName: String, in sourceApp: URL) -> URL? {
        let resourcesURL = sourceApp
            .appendingPathComponent("Contents")
            .appendingPathComponent("Resources", isDirectory: true)
        let rawURL = resourcesURL.appendingPathComponent(rawIconName)
        if FileManager.default.fileExists(atPath: rawURL.path) {
            return rawURL
        }

        let icnsURL = rawURL.appendingPathExtension("icns")
        if FileManager.default.fileExists(atPath: icnsURL.path) {
            return icnsURL
        }

        return nil
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = SettingsStore()
    private var settings = AppSettings(selectedConfigurationID: nil, configurations: [])
    private var displays: [DisplayInfo] = []
    private var selectedSourceApp: URL?

    private var window: NSWindow!
    private var configurationPopup: NSPopUpButton!
    private var monitorStack: NSStackView!
    private var statusLabel: NSTextField!
    private var desktopFields: [String: NSTextField] = [:]
    private var sourcePathField: NSTextField!
    private var variantNameField: NSTextField!
    private var bundleIDField: NSTextField!
    private var argumentsField: NSTextField!
    private var launchModePopup: NSPopUpButton!
    private var createVariantButton: NSButton!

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
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 650),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "SpaceSets"
        window.minSize = NSSize(width: 680, height: 560)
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
        root.addArrangedSubview(makeWrapperSection())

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

    private func makeWrapperSection() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(sectionTitle("Dock App Variants"))

        let sourceRow = horizontalRow()
        sourcePathField = NSTextField(labelWithString: "No app selected")
        sourcePathField.lineBreakMode = .byTruncatingMiddle
        sourcePathField.widthAnchor.constraint(greaterThanOrEqualToConstant: 420).isActive = true
        let chooseButton = NSButton(title: "Choose App...", target: self, action: #selector(chooseSourceApp(_:)))
        chooseButton.bezelStyle = .rounded
        sourceRow.addArrangedSubview(formLabel("Source"))
        sourceRow.addArrangedSubview(sourcePathField)
        sourceRow.addArrangedSubview(chooseButton)
        stack.addArrangedSubview(sourceRow)

        let nameRow = horizontalRow()
        variantNameField = editableTextField(placeholder: "Firefox Configuration A")
        nameRow.addArrangedSubview(formLabel("Name"))
        nameRow.addArrangedSubview(variantNameField)
        stack.addArrangedSubview(nameRow)

        let bundleRow = horizontalRow()
        bundleIDField = editableTextField(placeholder: "local.spacesets.firefox.configuration-a")
        bundleRow.addArrangedSubview(formLabel("Bundle ID"))
        bundleRow.addArrangedSubview(bundleIDField)
        stack.addArrangedSubview(bundleRow)

        let argumentsRow = horizontalRow()
        argumentsField = editableTextField(placeholder: "--profile Work")
        argumentsRow.addArrangedSubview(formLabel("Arguments"))
        argumentsRow.addArrangedSubview(argumentsField)
        stack.addArrangedSubview(argumentsRow)

        let launchModeRow = horizontalRow()
        launchModePopup = NSPopUpButton()
        launchModePopup.addItem(withTitle: "Dock Shortcut")
        launchModePopup.addItem(withTitle: "System Launch")
        launchModePopup.selectItem(at: 0)
        launchModePopup.widthAnchor.constraint(equalToConstant: 180).isActive = true
        launchModeRow.addArrangedSubview(formLabel("Mode"))
        launchModeRow.addArrangedSubview(launchModePopup)
        stack.addArrangedSubview(launchModeRow)

        let actions = horizontalRow()
        createVariantButton = NSButton(title: "Create Variant", target: self, action: #selector(createVariant(_:)))
        createVariantButton.bezelStyle = .rounded
        let revealButton = NSButton(title: "Reveal Variants", target: self, action: #selector(revealVariants(_:)))
        revealButton.bezelStyle = .rounded
        actions.addArrangedSubview(createVariantButton)
        actions.addArrangedSubview(revealButton)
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

    @objc private func chooseSourceApp(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.title = "Choose App"
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.applicationBundle]

        if panel.runModal() == .OK, let url = panel.url {
            selectedSourceApp = url
            sourcePathField.stringValue = url.path

            let baseName = url.deletingPathExtension().lastPathComponent
            let configName = selectedConfiguration?.name ?? "Variant"
            let variantName = "\(baseName) \(configName)"
            variantNameField.stringValue = variantName
            bundleIDField.stringValue = defaultBundleID(sourceApp: url, variantName: variantName)
        }
    }

    @objc private func createVariant(_ sender: Any?) {
        guard let sourceApp = selectedSourceApp else {
            setStatus("Choose a source app first.", isError: true)
            return
        }

        guard let name = variantNameField.stringValue.nonEmptyTrimmed else {
            setStatus("Enter a variant name.", isError: true)
            return
        }

        let bundleID = bundleIDField.stringValue.nonEmptyTrimmed ?? defaultBundleID(sourceApp: sourceApp, variantName: name)

        let parsedArguments: [String]
        do {
            parsedArguments = try ArgumentParser.parse(argumentsField.stringValue)
        } catch {
            setStatus(error.localizedDescription, isError: true)
            return
        }

        guard let launcherURL = Bundle.main.resourceURL?.appendingPathComponent("SpaceSetsLauncher"),
              FileManager.default.isExecutableFile(atPath: launcherURL.path) else {
            setStatus("The SpaceSetsLauncher helper is missing from the app bundle.", isError: true)
            return
        }

        let launchMode: VariantCreator.LaunchMode = launchModePopup.indexOfSelectedItem == 1 ? .systemLaunch : .dockShortcut
        createVariantButton.isEnabled = false
        setStatus("Creating \(name)...")

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let destination = try VariantCreator.createVariant(
                    sourceApp: sourceApp,
                    name: name,
                    bundleID: bundleID,
                    arguments: parsedArguments,
                    launchMode: launchMode,
                    launcherURL: launcherURL
                )
                DispatchQueue.main.async {
                    self.createVariantButton.isEnabled = true
                    self.setStatus("Created \(destination.path).")
                }
            } catch {
                DispatchQueue.main.async {
                    self.createVariantButton.isEnabled = true
                    self.setStatus(error.localizedDescription, isError: true)
                }
            }
        }
    }

    @objc private func revealVariants(_ sender: Any?) {
        do {
            let directory = try VariantCreator.wrappersDirectory()
            NSWorkspace.shared.activateFileViewerSelecting([directory])
        } catch {
            setStatus(error.localizedDescription, isError: true)
        }
    }

    private func defaultBundleID(sourceApp: URL, variantName: String) -> String {
        let sourceBundleID = Bundle(url: sourceApp)?.bundleIdentifier ?? sourceApp.deletingPathExtension().lastPathComponent
        return "local.spacesets.\(identifierComponent(sourceBundleID)).\(identifierComponent(variantName))"
    }

    private func identifierComponent(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        var output = ""
        for scalar in value.lowercased().unicodeScalars {
            if allowed.contains(scalar) {
                output.unicodeScalars.append(scalar)
            } else if scalar == "." {
                output.append(".")
            } else {
                output.append("-")
            }
        }

        while output.contains("--") {
            output = output.replacingOccurrences(of: "--", with: "-")
        }

        output = output.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        if output.first?.isNumber == true {
            output = "x" + output
        }
        return output.isEmpty ? "app" : output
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

    private func editableTextField(placeholder: String) -> NSTextField {
        let field = NSTextField(string: "")
        field.placeholderString = placeholder
        field.widthAnchor.constraint(equalToConstant: 500).isActive = true
        return field
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
