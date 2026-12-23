import AppKit
import Foundation

final class DesktopCollectionsDebugLog {
    static let shared = DesktopCollectionsDebugLog()

    let url: URL

    private let maximumBytes: UInt64 = 4 * 1024 * 1024
    private let queue = DispatchQueue(label: "io.github.konermann.desktopcollections.debug-log")
    private let formatter = ISO8601DateFormatter()

    private init() {
        url = AppPaths.logs.appendingPathComponent("debug.log")
        do {
            try SecureLocalStorage.prepareDirectory(AppPaths.logs)
            try Self.moveLegacyLog(to: url)
            try SecureLocalStorage.hardenFile(at: url)
        } catch {
            NSLog("Desktop Collections could not secure the debug log location: %@", error.localizedDescription)
        }
    }

    /// Early builds kept the log next to the settings.
    private static func moveLegacyLog(to url: URL) throws {
        let legacyURL = AppPaths.support.appendingPathComponent("debug.log")
        let fileManager = FileManager.default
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
        NSLog("Desktop Collections %@: %@", category, message)
        queue.async { [self] in
            let line = "\(formatter.string(from: Date())) [\(category)] \(message)\n"
            do {
                try SecureLocalStorage.append(
                    Data(line.utf8),
                    to: url,
                    maximumBytes: maximumBytes
                )
            } catch {
                NSLog("Desktop Collections DebugLog write failed: %@", error.localizedDescription)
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
            do {
                try SecureLocalStorage.write(Data(), to: url)
            } catch {
                NSLog("Desktop Collections DebugLog clear failed: %@", error.localizedDescription)
            }
        }
    }
}

func desktopCollectionsDebugLog(_ message: String, category: String = "General") {
    DesktopCollectionsDebugLog.shared.append(message, category: category)
}
