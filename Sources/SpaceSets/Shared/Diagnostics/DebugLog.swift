import AppKit
import Foundation

final class SpaceSetsDebugLog {
    static let shared = SpaceSetsDebugLog()

    let url: URL

    private let queue = DispatchQueue(label: "local.spacesets.debug-log")
    private let formatter = ISO8601DateFormatter()

    private init() {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SpaceSets", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseURL, withIntermediateDirectories: true)
        url = baseURL.appendingPathComponent("debug.log")
    }

    func append(_ message: String, category: String = "General") {
        let line = "\(formatter.string(from: Date())) [\(category)] \(message)\n"
        NSLog("SpaceSets %@: %@", category, message)
        queue.async { [url] in
            guard let data = line.data(using: .utf8) else {
                return
            }

            if FileManager.default.fileExists(atPath: url.path),
               let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                do {
                    try handle.seekToEnd()
                    try handle.write(contentsOf: data)
                } catch {
                    NSLog("SpaceSets DebugLog write failed: %@", error.localizedDescription)
                }
            } else {
                try? data.write(to: url, options: .atomic)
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
            try? "".write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

func spacesetsDebugLog(_ message: String, category: String = "General") {
    SpaceSetsDebugLog.shared.append(message, category: category)
}
