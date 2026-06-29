import AppKit
import Foundation

enum LaunchError: Error, CustomStringConvertible {
    case missingBundle
    case missingConfig(URL)
    case malformedConfig(URL)
    case missingLinkedExecutable(String)
    case missingSourceApp(String)
    case openFailed(String)

    var description: String {
        switch self {
        case .missingBundle:
            return "Could not resolve the shortcut app bundle."
        case .missingConfig(let url):
            return "Missing launch config at \(url.path)."
        case .malformedConfig(let url):
            return "Launch config is malformed at \(url.path)."
        case .missingLinkedExecutable(let path):
            return "Could not find the linked executable at \(path)."
        case .missingSourceApp(let path):
            return "Could not find the source app at \(path)."
        case .openFailed(let message):
            return message
        }
    }
}

enum LaunchMode: String {
    case dockShortcut
    case systemLaunch
}

struct LaunchConfig {
    var mode: LaunchMode
    var sourceAppPath: String
    var sourceBundleIdentifier: String?
    var linkedExecutable: String?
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
              let modeValue = plist["LaunchMode"] as? String,
              let mode = LaunchMode(rawValue: modeValue),
              let sourceAppPath = plist["SourceAppPath"] as? String else {
            throw LaunchError.malformedConfig(configURL)
        }

        return LaunchConfig(
            mode: mode,
            sourceAppPath: sourceAppPath,
            sourceBundleIdentifier: plist["SourceBundleIdentifier"] as? String,
            linkedExecutable: plist["LinkedExecutable"] as? String,
            arguments: plist["Arguments"] as? [String] ?? [],
            environment: stringDictionary(from: plist["Environment"])
        )
    }
}

final class SystemLaunchDelegate: NSObject, NSApplicationDelegate {
    private let config: LaunchConfig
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

private func execDockShortcut(_ config: LaunchConfig) throws -> Never {
    guard let bundleURL = Bundle.main.bundleURL as URL?,
          let linkedExecutable = config.linkedExecutable else {
        throw LaunchError.malformedConfig(Bundle.main.resourceURL ?? URL(fileURLWithPath: "."))
    }

    applyEnvironment(config.environment)

    let executableURL = bundleURL
        .appendingPathComponent("Contents")
        .appendingPathComponent("MacOS")
        .appendingPathComponent(linkedExecutable)

    guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
        throw LaunchError.missingLinkedExecutable(executableURL.path)
    }

    let launcherPath = CommandLine.arguments.first ?? executableURL.path
    let inheritedArguments = Array(CommandLine.arguments.dropFirst())
    let arguments = [launcherPath] + config.arguments + inheritedArguments
    let cArguments = arguments.map { strdup($0) } + [nil]
    defer {
        for pointer in cArguments where pointer != nil {
            free(pointer)
        }
    }

    execv(executableURL.path, cArguments)
    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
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

private func applyEnvironment(_ environment: [String: String]) {
    for (key, value) in environment {
        setenv(key, value, 1)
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
    switch config.mode {
    case .dockShortcut:
        try execDockShortcut(config)
    case .systemLaunch:
        let application = NSApplication.shared
        let delegate = SystemLaunchDelegate(config: config)
        application.delegate = delegate
        application.run()
    }
} catch {
    let message = "SpaceSetsLauncher: \(error)\n"
    FileHandle.standardError.write(Data(message.utf8))
    exit(1)
}
