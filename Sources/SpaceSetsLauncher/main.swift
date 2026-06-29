import AppKit
import Foundation

enum LaunchError: Error, CustomStringConvertible {
    case missingBundle
    case missingConfig(URL)
    case malformedConfig(URL)
    case missingSourceApp(String)
    case openFailed(String)

    var description: String {
        switch self {
        case .missingBundle:
            return "Could not resolve the wrapper app bundle."
        case .missingConfig(let url):
            return "Missing launch config at \(url.path)."
        case .malformedConfig(let url):
            return "Launch config is malformed at \(url.path)."
        case .missingSourceApp(let path):
            return "Could not find the source app at \(path)."
        case .openFailed(let message):
            return message
        }
    }
}

struct LaunchConfig {
    var sourceAppPath: String
    var sourceBundleIdentifier: String?
    var arguments: [String]
    var environment: [String: String]

    static func load() throws -> LaunchConfig {
        guard let resourcesURL = Bundle.main.resourceURL as URL? else {
            throw LaunchError.missingBundle
        }

        let configURL = resourcesURL.appendingPathComponent("SpaceSetsLaunch.plist")
        guard FileManager.default.fileExists(atPath: configURL.path) else {
            throw LaunchError.missingConfig(configURL)
        }

        let data = try Data(contentsOf: configURL)
        guard let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let sourceAppPath = plist["SourceAppPath"] as? String else {
            throw LaunchError.malformedConfig(configURL)
        }

        return LaunchConfig(
            sourceAppPath: sourceAppPath,
            sourceBundleIdentifier: plist["SourceBundleIdentifier"] as? String,
            arguments: plist["Arguments"] as? [String] ?? [],
            environment: stringDictionary(from: plist["Environment"])
        )
    }
}

final class LauncherDelegate: NSObject, NSApplicationDelegate {
    private let config: LaunchConfig
    private var statusItem: NSStatusItem?
    private var timer: Timer?
    private var hasSeenSourceApp = false

    init(config: LaunchConfig) {
        self.config = config
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        openSourceApp()
        startSourceAppWatcher()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSourceApp()
        return true
    }

    private func openSourceApp() {
        do {
            try launchSourceApp(config)
        } catch {
            showError(error)
        }
    }

    private func startSourceAppWatcher() {
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.checkSourceApp()
        }
    }

    private func checkSourceApp() {
        guard let bundleIdentifier = config.sourceBundleIdentifier else {
            return
        }

        let isRunning = NSWorkspace.shared.runningApplications.contains { app in
            app.bundleIdentifier == bundleIdentifier
        }

        if isRunning {
            hasSeenSourceApp = true
        } else if hasSeenSourceApp {
            NSApp.terminate(nil)
        }
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Could not open source app"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}

private func launchSourceApp(_ config: LaunchConfig) throws {
    guard FileManager.default.fileExists(atPath: config.sourceAppPath) else {
        throw LaunchError.missingSourceApp(config.sourceAppPath)
    }

    var openArguments: [String] = []
    for key in config.environment.keys.sorted() {
        if let value = config.environment[key] {
            openArguments.append("--env")
            openArguments.append("\(key)=\(value)")
        }
    }
    openArguments.append(config.sourceAppPath)

    if !config.arguments.isEmpty {
        openArguments.append("--args")
        openArguments.append(contentsOf: config.arguments)
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = openArguments

    let output = Pipe()
    process.standardOutput = output
    process.standardError = output

    try process.run()
    process.waitUntilExit()

    if process.terminationStatus != 0 {
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let message = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        throw LaunchError.openFailed(message?.isEmpty == false ? message! : "/usr/bin/open failed.")
    }
}

private func stringDictionary(from value: Any?) -> [String: String] {
    guard let dictionary = value as? [String: Any] else {
        return [:]
    }
    return dictionary.reduce(into: [:]) { result, item in
        if let stringValue = item.value as? String {
            result[item.key] = stringValue
        }
    }
}

do {
    let config = try LaunchConfig.load()
    let application = NSApplication.shared
    let delegate = LauncherDelegate(config: config)
    application.delegate = delegate
    application.run()
} catch {
    let message = "SpaceSetsLauncher: \(error)\n"
    FileHandle.standardError.write(Data(message.utf8))
    exit(1)
}
