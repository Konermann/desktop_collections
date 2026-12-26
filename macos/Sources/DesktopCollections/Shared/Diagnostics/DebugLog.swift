import Foundation

/// The only log file. It stays on this Mac, is limited in size, and must not contain links or titles.
final class DesktopCollectionsDebugLog {
    static let shared = DesktopCollectionsDebugLog(folder: AppPaths.logs)

    let url: URL

    private let maximumBytes: UInt64
    private let queue = DispatchQueue(label: "io.github.konermann.desktopcollections.debug-log", qos: .utility)
    private let formatter = ISO8601DateFormatter()
    private var openFile: FileHandle?

    init(folder: URL, maximumBytes: UInt64 = 4 * 1024 * 1024) {
        url = folder.appendingPathComponent("debug.log")
        self.maximumBytes = maximumBytes
        do {
            try SecureLocalStorage.prepareDirectory(folder)
            try Self.replaceLegacyLogs(in: folder, with: url)
            try SecureLocalStorage.hardenFile(at: url)
        } catch {
            NSLog("Desktop Collections could not prepare the debug log: %@", error.localizedDescription)
        }
    }

    /// Early builds kept the log next to the settings and window errors in a second file.
    private static func replaceLegacyLogs(in folder: URL, with url: URL) throws {
        let fileManager = FileManager.default
        let placementLog = folder.appendingPathComponent("window-placement.log")
        if fileManager.fileExists(atPath: placementLog.path) {
            try fileManager.removeItem(at: placementLog)
        }
        let legacyURL = AppPaths.support.appendingPathComponent("debug.log")
        guard legacyURL != url, fileManager.fileExists(atPath: legacyURL.path) else {
            return
        }
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: legacyURL)
        } else {
            try fileManager.moveItem(at: legacyURL, to: url)
        }
    }

    func append(_ message: String, category: String = "General") {
        let date = Date()
        queue.async { [self] in
            let line = Data("\(formatter.string(from: date)) [\(category)] \(message)\n".utf8)
            do {
                let file = try file()
                if try file.seekToEnd() + UInt64(line.count) > maximumBytes {
                    try file.truncate(atOffset: 0)
                    try file.write(contentsOf: Data("[Earlier entries were removed to limit the file size.]\n".utf8))
                }
                try file.write(contentsOf: line)
            } catch {
                openFile = nil
                NSLog("Desktop Collections could not write the debug log: %@", error.localizedDescription)
            }
        }
    }

    func read() -> String {
        queue.sync {
            (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        }
    }

    func clear() {
        queue.sync {
            try? file().truncate(atOffset: 0)
        }
    }

    /// Stays open between lines and starts a new file when someone deleted the old one.
    private func file() throws -> FileHandle {
        let exists = FileManager.default.fileExists(atPath: url.path)
        if exists, let openFile {
            return openFile
        }
        if !exists {
            try SecureLocalStorage.write(Data(), to: url)
        }
        let file = try FileHandle(forWritingTo: url)
        openFile = file
        return file
    }
}

func desktopCollectionsDebugLog(_ message: String, category: String = "General") {
    DesktopCollectionsDebugLog.shared.append(message, category: category)
}
