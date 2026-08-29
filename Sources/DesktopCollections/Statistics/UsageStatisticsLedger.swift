import Foundation

final class UsageStatisticsLedger {
    static let minimumRecordInterval: TimeInterval = 1.5
    static let maximumThrottleEntries = SwitcherUsageSizingPolicy.maximumTrackedApps * 2

    private let store: UsageStatisticsStore
    private let saveDelay: TimeInterval
    private let queue = DispatchQueue(label: "io.github.konermann.desktopcollections.usage-statistics")
    private let queueKey = DispatchSpecificKey<Void>()
    private var archive: UsageStatisticsArchive
    private var lastRecordedUptimeByFingerprint: [String: TimeInterval] = [:]
    private var pendingSave: DispatchWorkItem?
    private var isDirty = false

    init(store: UsageStatisticsStore, saveDelay: TimeInterval = 4) {
        self.store = store
        self.saveDelay = max(saveDelay, 0)
        archive = store.load()
        queue.setSpecific(key: queueKey, value: ())
    }

    func recordUsage(
        for rawKey: String,
        displayName: String,
        relatedRawKeys: [String] = [],
        monotonicTime: TimeInterval = ProcessInfo.processInfo.systemUptime,
        date: Date = Date()
    ) {
        guard let fingerprint = UsageAppKey.fingerprint(for: rawKey),
              monotonicTime.isFinite,
              monotonicTime >= 0 else {
            return
        }

        queue.async { [weak self] in
            guard let self else {
                return
            }
            let relatedFingerprints = Set(relatedRawKeys.compactMap(UsageAppKey.fingerprint))
            let allFingerprints = relatedFingerprints.union([fingerprint])
            let didMerge = self.archive.mergeRecords(
                from: relatedFingerprints,
                into: fingerprint,
                displayName: displayName
            )
            if didMerge {
                self.isDirty = true
            }

            if let previousTime = allFingerprints.compactMap({
                self.lastRecordedUptimeByFingerprint[$0]
            }).max() {
                guard monotonicTime >= previousTime,
                      monotonicTime - previousTime >= Self.minimumRecordInterval else {
                    if didMerge {
                        self.scheduleSave()
                    }
                    return
                }
            }

            for relatedFingerprint in allFingerprints {
                self.lastRecordedUptimeByFingerprint[relatedFingerprint] = monotonicTime
            }
            self.pruneThrottleEntriesIfNeeded()
            self.archive.record(fingerprint: fingerprint, displayName: displayName, at: date)
            self.isDirty = true
            self.scheduleSave()
        }
    }

    func sizingScores(for rawKeys: [String]) -> [String: Int] {
        synchronized {
            rawKeys.reduce(into: [String: Int]()) { result, rawKey in
                guard let fingerprint = UsageAppKey.fingerprint(for: rawKey) else {
                    return
                }
                result[rawKey] = archive.recordsByFingerprint[fingerprint]?.sizingScore ?? 0
            }
        }
    }

    func snapshot(displayNamesByRawKey: [String: String] = [:]) -> UsageStatisticsSnapshot {
        synchronized {
            let candidates = displayNamesByRawKey.reduce(
                into: [String: (rank: Int, name: String)]()
            ) { result, entry in
                guard let fingerprint = UsageAppKey.fingerprint(for: entry.key) else {
                    return
                }
                let name = UsageAppKey.sanitizedDisplayName(entry.value)
                let isRuntime = UsageAppKey.isRuntimeIdentifier(entry.key)
                let isUnknown = name == "Unknown App"
                let rank = (isUnknown ? 2 : 0) + (isRuntime ? 1 : 0)
                if let existing = result[fingerprint],
                   existing.rank < rank || (existing.rank == rank && existing.name <= name) {
                    return
                }
                result[fingerprint] = (rank, name)
            }
            let overrides = candidates.mapValues { $0.name }
            return archive.snapshot(displayNameOverrides: overrides)
        }
    }

    func clear() {
        synchronized {
            pendingSave?.cancel()
            pendingSave = nil
            archive = UsageStatisticsArchive()
            lastRecordedUptimeByFingerprint.removeAll()
            isDirty = true
            _ = persistIfNeeded()
        }
    }

    @discardableResult
    func removeStatistics(for rawKeys: [String]) -> Int {
        let fingerprints = Set(rawKeys.compactMap(UsageAppKey.fingerprint))
        guard !fingerprints.isEmpty else {
            return 0
        }

        return synchronized {
            let removedCount = archive.removeRecords(fingerprints: fingerprints)
            guard removedCount > 0 else {
                return 0
            }
            for fingerprint in fingerprints {
                lastRecordedUptimeByFingerprint.removeValue(forKey: fingerprint)
            }
            pendingSave?.cancel()
            pendingSave = nil
            isDirty = true
            _ = persistIfNeeded()
            return removedCount
        }
    }

    func flush() {
        synchronized {
            pendingSave?.cancel()
            pendingSave = nil
            _ = persistIfNeeded()
        }
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.pendingSave = nil
            _ = self?.persistIfNeeded()
        }
        pendingSave = workItem
        queue.asyncAfter(deadline: .now() + saveDelay, execute: workItem)
    }

    @discardableResult
    private func persistIfNeeded() -> Bool {
        guard isDirty else {
            return true
        }
        do {
            try store.save(archive)
            isDirty = false
            return true
        } catch {
            NSLog("Desktop Collections could not save usage statistics: \(error.localizedDescription)")
            return false
        }
    }

    private func pruneThrottleEntriesIfNeeded() {
        guard lastRecordedUptimeByFingerprint.count > Self.maximumThrottleEntries else {
            return
        }
        let retainedEntries = lastRecordedUptimeByFingerprint
            .sorted { lhs, rhs in
                lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
            }
            .prefix(SwitcherUsageSizingPolicy.maximumTrackedApps)
            .map { ($0.key, $0.value) }
        lastRecordedUptimeByFingerprint = Dictionary(uniqueKeysWithValues: retainedEntries)
    }

    private func synchronized<T>(_ operation: () -> T) -> T {
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            return operation()
        }
        return queue.sync(execute: operation)
    }
}
