import Foundation

/// Where the app belongs, and how it gets there.
///
/// Somebody may open it right on the disk image, and macOS runs a fresh download from a place of its own. The app can
/// neither update itself nor start at login from there.
struct Relocation {
    enum Step: Equatable {
        /// Applications has this version already, or a newer one.
        case open(URL)
        /// - Parameter old: The version that goes for it, if it is an older one.
        case move(to: URL, replacing: String?)
    }

    /// Tells the copy in Applications that it was started from another one. It shows a window then, and does not ask again.
    static let argument = "--moved"
    /// Browsers put it on every download.
    private static let downloadMark = "com.apple.quarantine"

    var bundle = Bundle.main.bundleURL
    /// For all accounts of this Mac, and only for this one.
    var folders = [
        URL(fileURLWithPath: "/Applications", isDirectory: true),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    ]

    var isNeeded: Bool {
        let volume = try? bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey, .volumeIsLocalKey])
        return bundle.path.contains("/AppTranslocation/") || volume?.volumeIsReadOnly == true && volume?.volumeIsLocal == true
    }

    var version: String? {
        version(of: bundle)
    }

    var nextStep: Step {
        let places = folders.map { $0.appendingPathComponent(bundle.lastPathComponent, isDirectory: true) }
        if let current = places.first(where: isCurrent) {
            return .open(current)
        }
        // The same choice as in install.sh.
        let files = FileManager.default
        let isOnlyForMe = !files.isWritableFile(atPath: folders[0].path) || files.fileExists(atPath: places[1].path)
        let target = places[isOnlyForMe ? 1 : 0], old = version(of: target)
        return .move(to: target, replacing: old == version ? nil : old)
    }

    /// The new app is complete before the old one goes.
    func move(to target: URL) throws {
        let files = FileManager.default, parent = target.deletingLastPathComponent()
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: parent, create: true)
        defer { try? files.removeItem(at: folder) }
        let copy = folder.appendingPathComponent(target.lastPathComponent, isDirectory: true)
        try files.copyItem(at: bundle, to: copy)
        Self.removeDownloadMark(from: copy)
        guard files.fileExists(atPath: target.path) else {
            try files.moveItem(at: copy, to: target)
            return
        }
        guard version(of: target) != nil else {
            throw UpdateError("\(target.path) is a different app.")
        }
        _ = try files.replaceItemAt(target, withItemAt: copy, options: .usingNewMetadataOnly)
    }

    /// Whether this copy has nothing new for that one.
    private func isCurrent(_ installed: URL) -> Bool {
        guard let own = version, let other = version(of: installed) else {
            return false
        }
        guard own != other else {
            return !Self.runsElsewhere(installed)
        }
        // Test versions only count as the same or as different.
        guard let ownNumber = AppVersion(own), let otherNumber = AppVersion(other) else {
            return false
        }
        return otherNumber > ownNumber
    }

    /// Only the Finder adds to the mark that a user has moved the app. After a copy with another program, macOS never
    /// runs it from its real place.
    private static func runsElsewhere(_ app: URL) -> Bool {
        var mark = [CChar](repeating: 0, count: 256)
        guard getxattr(app.path, downloadMark, &mark, mark.count - 1, 0, 0) > 0 else {
            return false
        }
        return strtoul(mark, nil, 16) & 0x0100 == 0
    }

    /// Whoever sees the question has allowed this app already. With the mark, macOS would block it once more.
    private static func removeDownloadMark(from app: URL) {
        let contents = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        for file in [app] + contents {
            removexattr(file.path, downloadMark, XATTR_NOFOLLOW)
        }
    }

    /// Nothing if there is no app, or a different one. `Bundle` would keep what it has read once.
    private func version(of app: URL) -> String? {
        func information(_ app: URL) -> NSDictionary? {
            NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        }
        let found = information(app)
        guard let identifier = found?["CFBundleIdentifier"] as? String,
              identifier == information(bundle)?["CFBundleIdentifier"] as? String else {
            return nil
        }
        return found?["CFBundleShortVersionString"] as? String
    }
}
