import Foundation

final class SpaceSetsProfiler {
    private static let lock = NSLock()
    private static var nextIdentifier = 0

    let id: String
    let name: String
    private let startTime: TimeInterval
    private var lastStepTime: TimeInterval

    init(_ name: String, metadata: String = "") {
        self.id = Self.nextID()
        self.name = name
        self.startTime = Self.now
        self.lastStepTime = startTime
        log("begin", elapsedMs: 0, totalMs: 0, metadata: metadata)
    }

    @discardableResult
    func measure<T>(_ step: String, metadata: String = "", _ work: () throws -> T) rethrows -> T {
        let stepStart = Self.now
        defer {
            let endTime = Self.now
            lastStepTime = endTime
            log(
                "step",
                step: step,
                elapsedMs: Self.milliseconds(from: stepStart, to: endTime),
                totalMs: Self.milliseconds(from: startTime, to: endTime),
                metadata: metadata
            )
        }
        return try work()
    }

    func mark(_ step: String, metadata: String = "") {
        let markTime = Self.now
        log(
            "mark",
            step: step,
            elapsedMs: Self.milliseconds(from: lastStepTime, to: markTime),
            totalMs: Self.milliseconds(from: startTime, to: markTime),
            metadata: metadata
        )
        lastStepTime = markTime
    }

    func end(_ metadata: String = "") {
        let endTime = Self.now
        log(
            "end",
            elapsedMs: Self.milliseconds(from: lastStepTime, to: endTime),
            totalMs: Self.milliseconds(from: startTime, to: endTime),
            metadata: metadata
        )
    }

    @discardableResult
    static func measure<T>(
        _ name: String,
        thresholdMs: Double = 0,
        metadata: String = "",
        _ work: () throws -> T
    ) rethrows -> T {
        let startTime = now
        defer {
            let durationMs = milliseconds(from: startTime, to: now)
            if durationMs >= thresholdMs {
                let metadataSuffix = metadata.isEmpty ? "" : " \(metadata)"
                spacesetsDebugLog(
                    "slow name=\(name) durationMs=\(format(durationMs)) thresholdMs=\(format(thresholdMs))\(metadataSuffix)",
                    category: "Profiler"
                )
            }
        }
        return try work()
    }

    private func log(
        _ event: String,
        step: String? = nil,
        elapsedMs: Double,
        totalMs: Double,
        metadata: String
    ) {
        let stepText = step.map { " step=\($0)" } ?? ""
        let metadataSuffix = metadata.isEmpty ? "" : " \(metadata)"
        spacesetsDebugLog(
            "id=\(id) name=\(name) event=\(event)\(stepText) elapsedMs=\(Self.format(elapsedMs)) totalMs=\(Self.format(totalMs))\(metadataSuffix)",
            category: "Profiler"
        )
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

    private static func nextID() -> String {
        lock.lock()
        defer { lock.unlock() }
        nextIdentifier += 1
        return String(nextIdentifier)
    }
}
