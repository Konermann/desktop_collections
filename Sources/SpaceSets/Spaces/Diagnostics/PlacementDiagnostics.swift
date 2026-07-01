import Foundation

enum PlacementDiagnostics {
    private static let maxLogBytes: UInt64 = 512 * 1024

    static var logURL: URL? {
        guard let libraryURL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first else {
            return nil
        }
        return libraryURL
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("SpaceSets", isDirectory: true)
            .appendingPathComponent("window-placement.log", isDirectory: false)
    }

    static func append(_ message: String) {
        guard let url = logURL else {
            return
        }

        do {
            let directoryURL = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attributes[.size] as? NSNumber,
               size.uint64Value > maxLogBytes {
                try? FileManager.default.removeItem(at: url)
            }

            let timestamp = ISO8601DateFormatter().string(from: Date())
            let data = Data("[\(timestamp)] \(message)\n".utf8)
            if FileManager.default.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                try handle.close()
            } else {
                try data.write(to: url, options: .atomic)
            }
        } catch {
            NSLog("SpaceSets could not write placement diagnostic: \(error.localizedDescription)")
        }
    }

    static func contents() -> String {
        guard let url = logURL else {
            return "Placement log path is unavailable."
        }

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
