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
            return "Could not resolve the wrapper app bundle."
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

func run() throws {
    guard let bundleURL = Bundle.main.bundleURL as URL?,
          let resourcesURL = Bundle.main.resourceURL as URL? else {
        throw LaunchError.missingBundle
    }

    let configURL = resourcesURL.appendingPathComponent("SpaceSetsLaunch.plist")
    guard FileManager.default.fileExists(atPath: configURL.path) else {
        throw LaunchError.missingConfig(configURL)
    }

    let data = try Data(contentsOf: configURL)
    guard let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
        throw LaunchError.malformedConfig(configURL)
    }

    if let linkedExecutable = plist["LinkedExecutable"] as? String {
        applyEnvironment(stringDictionary(from: plist["Environment"]))
        try execLinkedExecutable(
            bundleURL: bundleURL,
            linkedExecutable: linkedExecutable,
            configuredArguments: plist["Arguments"] as? [String] ?? []
        )
    }

    guard let sourceAppPath = plist["SourceAppPath"] as? String else {
        throw LaunchError.malformedConfig(configURL)
    }

    try openSourceApp(
        sourceAppPath: sourceAppPath,
        configuredArguments: plist["Arguments"] as? [String] ?? [],
        openAsNewInstance: plist["OpenAsNewInstance"] as? Bool ?? false,
        environment: stringDictionary(from: plist["Environment"])
    )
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

private func execLinkedExecutable(bundleURL: URL, linkedExecutable: String, configuredArguments: [String]) throws -> Never {
    let executableURL = bundleURL
        .appendingPathComponent("Contents")
        .appendingPathComponent("MacOS")
        .appendingPathComponent(linkedExecutable)

    guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
        throw LaunchError.missingLinkedExecutable(executableURL.path)
    }

    let launcherPath = CommandLine.arguments.first ?? executableURL.path
    let inheritedArguments = Array(CommandLine.arguments.dropFirst())
    let arguments = [launcherPath] + configuredArguments + inheritedArguments
    let cArguments = arguments.map { strdup($0) } + [nil]
    defer {
        for pointer in cArguments where pointer != nil {
            free(pointer)
        }
    }

    execv(executableURL.path, cArguments)
    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
}

private func openSourceApp(sourceAppPath: String, configuredArguments: [String], openAsNewInstance: Bool, environment: [String: String]) throws {
    guard FileManager.default.fileExists(atPath: sourceAppPath) else {
        throw LaunchError.missingSourceApp(sourceAppPath)
    }

    applyEnvironment(environment)

    let inheritedArguments = Array(CommandLine.arguments.dropFirst())

    var openArguments: [String] = []
    if openAsNewInstance {
        openArguments.append("-n")
    }
    openArguments.append(sourceAppPath)

    let appArguments = configuredArguments + inheritedArguments
    if !appArguments.isEmpty {
        openArguments.append("--args")
        openArguments.append(contentsOf: appArguments)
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

do {
    try run()
} catch {
    let message = "SpaceSetsLauncher: \(error)\n"
    FileHandle.standardError.write(Data(message.utf8))
    exit(1)
}
