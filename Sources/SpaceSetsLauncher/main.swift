import Foundation

enum LaunchError: Error, CustomStringConvertible {
    case missingBundle
    case missingConfig(URL)
    case malformedConfig(URL)
    case missingExecutable(String)

    var description: String {
        switch self {
        case .missingBundle:
            return "Could not resolve the wrapper app bundle."
        case .missingConfig(let url):
            return "Missing launch config at \(url.path)."
        case .malformedConfig(let url):
            return "Launch config is malformed at \(url.path)."
        case .missingExecutable(let name):
            return "Could not find the original executable named \(name)."
        }
    }
}

func run() throws -> Never {
    guard let bundleURL = Bundle.main.bundleURL as URL?,
          let resourcesURL = Bundle.main.resourceURL as URL? else {
        throw LaunchError.missingBundle
    }

    let configURL = resourcesURL.appendingPathComponent("SpaceSetsLaunch.plist")
    guard FileManager.default.fileExists(atPath: configURL.path) else {
        throw LaunchError.missingConfig(configURL)
    }

    let data = try Data(contentsOf: configURL)
    guard let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
          let originalExecutable = plist["OriginalExecutable"] as? String else {
        throw LaunchError.malformedConfig(configURL)
    }

    let configuredArguments = plist["Arguments"] as? [String] ?? []
    let executableURL = bundleURL
        .appendingPathComponent("Contents")
        .appendingPathComponent("MacOS")
        .appendingPathComponent(originalExecutable)

    guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
        throw LaunchError.missingExecutable(originalExecutable)
    }

    let inheritedArguments = Array(CommandLine.arguments.dropFirst())
    let arguments = [executableURL.path] + configuredArguments + inheritedArguments
    let cArguments = arguments.map { strdup($0) } + [nil]
    defer {
        for pointer in cArguments where pointer != nil {
            free(pointer)
        }
    }

    execv(executableURL.path, cArguments)
    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
}

do {
    try run()
} catch {
    let message = "SpaceSetsLauncher: \(error)\n"
    FileHandle.standardError.write(Data(message.utf8))
    exit(1)
}
