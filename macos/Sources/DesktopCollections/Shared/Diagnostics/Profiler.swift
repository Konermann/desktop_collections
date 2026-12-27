import Foundation

enum DesktopCollectionsProfiler {
    @discardableResult
    static func measure<T>(
        _ name: String,
        thresholdMs: Double = 0,
        metadata: @autoclosure () -> String = "",
        _ work: () throws -> T
    ) rethrows -> T {
        let startTime = now
        defer {
            let durationMs = milliseconds(from: startTime, to: now)
            if durationMs >= thresholdMs {
                let metadata = metadata()
                let metadataSuffix = metadata.isEmpty ? "" : " \(metadata)"
                desktopCollectionsDebugLog(
                    "slow name=\(name) durationMs=\(format(durationMs)) thresholdMs=\(format(thresholdMs))\(metadataSuffix)",
                    category: "Profiler"
                )
            }
        }
        return try work()
    }

    private static var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    private static func milliseconds(from start: TimeInterval, to end: TimeInterval) -> Double {
        max(0, (end - start) * 1000)
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}
