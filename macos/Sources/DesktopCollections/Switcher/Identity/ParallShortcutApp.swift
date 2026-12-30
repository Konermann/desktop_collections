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

    /// The app that this copy runs.
    var targetBundle: Bundle? {
        // ".../Firefox.app/Contents/MacOS/firefox"
        let executableBundle = executablePath.flatMap { path in
            Bundle(url: URL(fileURLWithPath: path).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
        }
        if let executableBundle, executableBundle.bundleIdentifier == targetBundleID {
            return executableBundle
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: targetBundleID).flatMap(Bundle.init(url:))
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
    static func shortcutApps(in folders: [URL]) -> [ParallShortcutApp] {
        folders
            .flatMap { folder in
                (try? FileManager.default.contentsOfDirectory(
                    at: folder,
                    includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles]
                )) ?? []
            }
            .compactMap(shortcutApp(at:))
            .sorted {
                $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
    }

    private static func shortcutApp(at appURL: URL) -> ParallShortcutApp? {
        // A Bundle would stay in memory for each app on this Mac.
        guard appURL.pathExtension == "app",
              let info = CFBundleCopyInfoDictionaryInDirectory(appURL as CFURL) as? [String: Any],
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
    /// Where Parall puts its copies. Tests have a folder of their own.
    var applicationFolders = [URL(fileURLWithPath: "/Applications", isDirectory: true)] +
        FileManager.default.urls(for: .applicationDirectory, in: .userDomainMask)

    init(app: AppCoordinator) {
        self.app = app
    }

    func parallShortcutApps() -> [ParallShortcutApp] {
        let identityService = app.switcherCoordinator.appIdentityService
        if let known = identityService.parallShortcutAppsCache {
            return known
        }
        let shortcuts = ParallShortcutScanner.shortcutApps(in: applicationFolders)
        identityService.parallShortcutAppsCache = shortcuts
        return shortcuts
    }

    func clearSwitcherAppIdentityCaches() {
        app.switcherCoordinator.appIdentityService.clearCaches()
        SwitcherIconCache.shared.clear()
    }
}
