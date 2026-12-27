import Foundation

/// The apps that already have a place when somebody starts for the first time. They also show what the places are for.
enum StartingApps {
    /// For short tasks, so that nobody has to see them all the time.
    private static let searchOnly = ["Calculator", "Calendar", "Notes", "System Settings"].map { "/System/Applications/\($0).app" }
    private static let finder = "/System/Library/CoreServices/Finder.app"

    static func add(to settings: inout AppSettings) {
        settings.switcherCollectionApps = [
            AppCoordinator.switcherQuickAccessKey: apps(at: [finder]),
            AppCoordinator.switcherSearchOnlyKey: apps(at: searchOnly)
        ]
        settings.switcherEverywhereAppsDisplayMode = .separateTopRow
        // Not by its path, because it can move to another folder.
        settings.switcherBlocklist = [
            SwitcherBlockedApp(id: RoutedApplicationPathPolicy.ownBundleIdentifier, name: "Desktop Collections")
        ]
    }

    private static func apps(at paths: [String]) -> [SwitcherKnownApp] {
        paths.filter(FileManager.default.fileExists).map { path in
            // In the language of the user, and with an extension only if the Finder shows one.
            let name = FileManager.default.displayName(atPath: path)
            return SwitcherKnownApp(id: path, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name)
        }
    }
}
