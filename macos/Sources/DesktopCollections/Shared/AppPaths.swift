import Foundation

/// Every folder Desktop Collections writes to, in the places macOS expects them.
enum AppPaths {
    private static let folderName = "Desktop Collections"

    /// Sends all files to another folder. Developer tools set this so they never touch real user data.
    static var overrideDirectory: URL?

    /// Settings and usage statistics.
    static var support: URL {
        directory(.applicationSupportDirectory)
    }

    /// Logs, which Console.app lists under "Log Reports".
    static var logs: URL {
        directory(.libraryDirectory, subfolder: "Logs")
    }

    private static func directory(
        _ searchPath: FileManager.SearchPathDirectory,
        subfolder: String? = nil
    ) -> URL {
        if let overrideDirectory {
            return overrideDirectory
        }
        var url = FileManager.default.urls(for: searchPath, in: .userDomainMask)[0]
        if let subfolder {
            url.appendPathComponent(subfolder, isDirectory: true)
        }
        return url.appendingPathComponent(folderName, isDirectory: true)
    }
}
