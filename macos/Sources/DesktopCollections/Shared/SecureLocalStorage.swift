import Foundation

enum SecureLocalStorage {
    static let directoryPermissions = 0o700
    static let filePermissions = 0o600

    static func prepareDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: directoryPermissions]
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: directoryPermissions],
            ofItemAtPath: url.path
        )
    }

    static func write(_ data: Data, to url: URL) throws {
        try prepareDirectory(url.deletingLastPathComponent())
        try data.write(to: url, options: .atomic)
        try hardenFile(at: url)
    }

    /// Where the copy of a damaged file goes: "settings.json" becomes "settings.invalid.json".
    static func damagedCopyURL(of url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("invalid").appendingPathExtension(url.pathExtension)
    }

    /// Keeps a damaged file for repair before new data replaces it.
    static func copyDamagedFile(at url: URL) throws {
        let copyURL = damagedCopyURL(of: url)
        try removeDamagedCopy(of: url)
        try FileManager.default.copyItem(at: url, to: copyURL)
        try hardenFile(at: copyURL)
    }

    static func removeDamagedCopy(of url: URL) throws {
        let copyURL = damagedCopyURL(of: url)
        if FileManager.default.fileExists(atPath: copyURL.path) {
            try FileManager.default.removeItem(at: copyURL)
        }
    }

    static func hardenFile(at url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return
        }
        try FileManager.default.setAttributes(
            [.posixPermissions: filePermissions],
            ofItemAtPath: url.path
        )
    }
}
