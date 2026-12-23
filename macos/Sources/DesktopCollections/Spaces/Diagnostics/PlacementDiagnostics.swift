import Foundation

enum PlacementDiagnostics {
    private static let maxLogBytes: UInt64 = 512 * 1024
    private static let queue = DispatchQueue(label: "io.github.konermann.desktopcollections.placement-diagnostics")

    private static var logURL: URL {
        AppPaths.logs.appendingPathComponent("window-placement.log", isDirectory: false)
    }

    static func secureExistingLog() {
        let url = logURL
        queue.sync {
            do {
                try SecureLocalStorage.prepareDirectory(url.deletingLastPathComponent())
                try SecureLocalStorage.hardenFile(at: url)
            } catch {
                NSLog("Desktop Collections could not secure placement diagnostics: \(error.localizedDescription)")
            }
        }
    }

    static func append(_ message: String) {
        let url = logURL
        queue.sync {
            do {
                let timestamp = ISO8601DateFormatter().string(from: Date())
                try SecureLocalStorage.append(
                    Data("[\(timestamp)] \(message)\n".utf8),
                    to: url,
                    maximumBytes: maxLogBytes
                )
            } catch {
                NSLog("Desktop Collections could not write placement diagnostic: \(error.localizedDescription)")
            }
        }
    }

    static func contents() -> String {
        let url = logURL
        return queue.sync {
            guard FileManager.default.fileExists(atPath: url.path) else {
                return "No placement log yet.\n\nPath: \(url.path)"
            }

            do {
                let value = try String(contentsOf: url, encoding: .utf8)
                return "Path: \(url.path)\n\n\(value)"
            } catch {
                return "Could not read placement log at \(url.path): \(error.localizedDescription)"
            }
        }
    }
}
