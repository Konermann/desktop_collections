import AppKit
import Foundation

struct ParallShortcutApp {
    var bundleURL: URL
    var bundleID: String
    var displayName: String
    var targetBundleID: String
    var executablePath: String?
    var homeDirectory: String?
    var dataStoragePath: String?
    var arguments: String?

    var bundlePath: String {
        bundleURL.standardizedFileURL.path
    }

    var aliases: Set<String> {
        var result: Set<String> = [
            bundleID,
            bundlePath,
            displayName
        ]
        if let homeDirectory {
            result.insert(homeDirectory)
        }
        if let dataStoragePath {
            result.insert(dataStoragePath)
        }
        if let arguments {
            result.insert(arguments)
            result.insert(arguments.replacingOccurrences(of: "\"", with: ""))
        }
        return result
    }

    func matches(anyOf identifiers: Set<String>) -> Bool {
        !aliases.isDisjoint(with: identifiers)
    }
}

enum ParallShortcutScanner {
    static func shortcutApps(cache: inout [ParallShortcutApp]?) -> [ParallShortcutApp] {
        if let cache {
            return cache
        }

        let fileManager = FileManager.default
        var applicationDirectories = Set<String>()
        applicationDirectories.insert("/Applications")
        for url in fileManager.urls(for: .applicationDirectory, in: .userDomainMask) {
            applicationDirectories.insert(url.standardizedFileURL.path)
        }

        let shortcuts = applicationDirectories
            .flatMap { directoryPath -> [ParallShortcutApp] in
                let directoryURL = URL(fileURLWithPath: directoryPath, isDirectory: true)
                guard let appURLs = try? fileManager.contentsOfDirectory(
                    at: directoryURL,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                ) else {
                    return []
                }

                return appURLs.compactMap(shortcutApp(at:))
            }
            .sorted {
                $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }

        cache = shortcuts
        return shortcuts
    }

    private static func shortcutApp(at appURL: URL) -> ParallShortcutApp? {
        guard appURL.pathExtension == "app",
              let bundle = Bundle(url: appURL),
              let info = bundle.infoDictionary,
              let bundleID = nonEmptyString(info["CFBundleIdentifier"]),
              let targetBundleID = nonEmptyString(info["ParallAppBundleId"]) else {
            return nil
        }

        let displayName = nonEmptyString(info["CFBundleDisplayName"]) ??
            nonEmptyString(info["CFBundleName"]) ??
            appURL.deletingPathExtension().lastPathComponent

        return ParallShortcutApp(
            bundleURL: appURL,
            bundleID: bundleID,
            displayName: displayName,
            targetBundleID: targetBundleID,
            executablePath: nonEmptyString(info["ParallExecutable"]),
            homeDirectory: nonEmptyString(info["ParallHomeDirectory"]),
            dataStoragePath: nonEmptyString(info["ParallDataStorage"]),
            arguments: nonEmptyString(info["ParallArguments"])
        )
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let string = value as? String else {
            return nil
        }

        let trimmedString = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedString.isEmpty ? nil : trimmedString
    }
}

final class SwitcherAppIdentityCacheController {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    func parallShortcutApps() -> [ParallShortcutApp] {
        ParallShortcutScanner.shortcutApps(cache: &app.switcherCoordinator.appIdentityService.parallShortcutAppsCache)
    }

    func clearSwitcherAppIdentityCaches() {
        app.switcherCoordinator.appIdentityService.clearCaches()
        SwitcherIconCache.shared.clear()
    }
}
