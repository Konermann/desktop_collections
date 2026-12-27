import AppKit
import Foundation

final class SwitcherIconCache {
    static let shared = SwitcherIconCache()

    private let cache: NSCache<NSString, NSImage>

    init(countLimit: Int = 180) {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = countLimit
        self.cache = cache
    }

    func icon(forFilePath path: String) -> NSImage? {
        guard !path.isEmpty else {
            return nil
        }
        let key = "file:\(path)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let image = Self.loadIcon(forFilePath: path) else {
            return nil
        }
        cache.setObject(image, forKey: key)
        return image
    }

    static func loadIcon(forFilePath path: String) -> NSImage? {
        guard FileManager.default.fileExists(atPath: path) else {
            return nil
        }
        // The icon of a symbolic link, such as /Applications/Safari.app, carries an alias badge.
        return NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: path).resolvingSymlinksInPath().path)
    }

    func icon(forApplication application: NSRunningApplication) -> NSImage? {
        if let bundlePath = application.facts.bundlePath {
            let key = "app:\(bundlePath)" as NSString
            if let cached = cache.object(forKey: key) {
                return cached
            }
            if let image = application.icon {
                cache.setObject(image, forKey: key)
                return image
            }
        }
        let pidKey = "pid:\(application.facts.processID)" as NSString
        if let cached = cache.object(forKey: pidKey) {
            return cached
        }
        guard let image = application.icon else {
            return nil
        }
        cache.setObject(image, forKey: pidKey)
        return image
    }

    func clear() {
        cache.removeAllObjects()
        SwitcherIconPictures.shared.clear()
    }
}
