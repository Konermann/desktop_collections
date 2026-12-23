import AppKit
import Foundation

final class SwitcherIconCache {
    static let shared = SwitcherIconCache()

    private let cache: NSCache<NSString, NSImage>
    private let warmupQueue = DispatchQueue(
        label: "io.github.konermann.desktopcollections.icon-warmup",
        qos: .utility
    )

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
        guard FileManager.default.fileExists(atPath: path) else {
            return nil
        }
        // The icon of a symbolic link, such as /Applications/Safari.app, carries an alias badge.
        let resolvedPath = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        let image = NSWorkspace.shared.icon(forFile: resolvedPath)
        cache.setObject(image, forKey: key)
        return image
    }

    func icon(forApplication application: NSRunningApplication) -> NSImage? {
        if let bundlePath = application.bundleURL?.standardizedFileURL.path,
           !bundlePath.isEmpty {
            let key = "app:\(bundlePath)" as NSString
            if let cached = cache.object(forKey: key) {
                return cached
            }
            if let image = application.icon {
                cache.setObject(image, forKey: key)
                return image
            }
        }
        let pidKey = "pid:\(application.processIdentifier)" as NSString
        if let cached = cache.object(forKey: pidKey) {
            return cached
        }
        guard let image = application.icon else {
            return nil
        }
        cache.setObject(image, forKey: pidKey)
        return image
    }

    func prewarm(filePaths: [String], maxCount: Int = 32) {
        let uniquePaths = Array(
            filePaths.reduce(into: [String]()) { result, path in
                guard !path.isEmpty,
                      result.count < maxCount,
                      !result.contains(path),
                      cache.object(forKey: "file:\(path)" as NSString) == nil else {
                    return
                }
                result.append(path)
            }
        )
        guard !uniquePaths.isEmpty else {
            return
        }
        warmupQueue.async { [weak self] in
            guard let self else {
                return
            }
            for path in uniquePaths {
                _ = self.icon(forFilePath: path)
            }
        }
    }

    func clear() {
        cache.removeAllObjects()
    }
}
