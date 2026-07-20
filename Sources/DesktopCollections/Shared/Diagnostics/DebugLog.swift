import AppKit
import Foundation

final class DesktopCollectionsDebugLog {
    static let shared = DesktopCollectionsDebugLog()

    let url: URL

    private let maximumBytes: UInt64 = 4 * 1024 * 1024
    private let queue = DispatchQueue(label: "io.github.konermann.desktopcollections.debug-log")
    private let formatter = ISO8601DateFormatter()

    private init() {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Desktop Collections", isDirectory: true)
        url = baseURL.appendingPathComponent("debug.log")
        do {
            try SecureLocalStorage.prepareDirectory(baseURL)
            try SecureLocalStorage.hardenFile(at: url)
        } catch {
            NSLog("Desktop Collections could not secure the debug log location: %@", error.localizedDescription)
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
