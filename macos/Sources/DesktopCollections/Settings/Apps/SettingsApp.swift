import AppKit

/// Where an app can appear.
enum AppPlace: Hashable {
    case collection(UUID)
    case quickAccess
    /// Shows up only when somebody types its name. Excludes the other places.
    case searchOnly
    /// Never appears, but keeps its other places for later.
    case hidden
}

/// An app as the settings show it.
struct SettingsApp: Identifiable {
    /// As in the settings file, with the original name.
    let entry: SwitcherKnownApp
    let name: String
    let isRunning: Bool
    let places: Set<AppPlace>
    let opensWindowPerCollection: Bool
    let isOnAllDesktops: Bool
    /// Loaded when it is drawn, because the list of all apps is long.
    let icon: () -> NSImage

    var id: String {
        entry.id
    }
}

/// The apps on this Mac.
enum InstalledApplications {
    static let folders = [URL(fileURLWithPath: "/Applications", isDirectory: true)] +
        FileManager.default.urls(for: .applicationDirectory, in: .userDomainMask) +
        [URL(fileURLWithPath: "/System/Applications", isDirectory: true)]

    /// Looks into the folders and one level below, for example into "Utilities".
    static func urls(in folders: [URL] = folders) -> [URL] {
        let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app", isDirectory: true)
        return folders.flatMap { folder in
            contents(of: folder).flatMap { url in
                url.pathExtension == "app" ? [url] : contents(of: url).filter { $0.pathExtension == "app" }
            }
        } + [finder]
    }

    private static func contents(of folder: URL) -> [URL] {
        let urls = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        return urls ?? []
    }
}
