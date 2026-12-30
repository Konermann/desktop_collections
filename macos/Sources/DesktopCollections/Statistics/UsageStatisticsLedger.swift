import Foundation

final class UsageStatisticsLedger {
    /// Where somebody was: an app, as the settings call it, and its collection.
    struct Place {
        var app: String
        var collection: UUID?
    }

    static let minimumRecordInterval: TimeInterval = 1.5
    static let maximumThrottleEntries = SwitcherUsageSizingPolicy.maximumTrackedApps * 2

    private let store: UsageStatisticsStore
    private let journal: ActivityJournal
    private let saveDelay: TimeInterval
    private let queue = DispatchQueue(label: "io.github.konermann.desktopcollections.usage-statistics")
    private let queueKey = DispatchSpecificKey<Void>()
    private let scoreCacheLock = NSLock()
    private var sizingScoresByFingerprint: [String: Int] = [:]
    private var archive: UsageStatisticsArchive
    private var lastRecordedUptimeByFingerprint: [String: TimeInterval] = [:]
    private var pendingSave: DispatchWorkItem?
    private var isDirty = false

    init(store: UsageStatisticsStore, saveDelay: TimeInterval = 4) {
        self.store = store
        journal = ActivityJournal(url: store.url.deletingLastPathComponent().appendingPathComponent("activity.tsv"))
        self.saveDelay = max(saveDelay, 0)
        archive = store.load()
        queue.setSpecific(key: queueKey, value: ())
        syncSizingScoreCache()
    }

    func recordUsage(
        for rawKey: String,
        displayName: String,
        relatedRawKeys: [String] = [],
        collection: UUID? = nil,
        origin: Place? = nil,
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
                self.syncSizingScoreCache()
                self.rename(relatedFingerprints, to: fingerprint)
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
            if let place = Self.place(Place(app: rawKey, collection: collection)) {
                let event = ActivityEvent(
                    hour: ActivityEvent.hour(of: date),
                    place: place,
                    origin: origin.flatMap(Self.place)
                )
                self.journal.append(event)
            }
            self.syncSizingScoreCache()
            self.isDirty = true
            self.scheduleSave()
        }
    }

    func sizingScores(for rawKeys: [String]) -> [String: Int] {
        scoreCacheLock.lock()
        let scoresSnapshot = sizingScoresByFingerprint
        scoreCacheLock.unlock()

        var result: [String: Int] = [:]
        result.reserveCapacity(rawKeys.count)
        for rawKey in rawKeys {
            guard let fingerprint = UsageAppKey.fingerprint(for: rawKey) else {
                continue
            }
            result[rawKey] = scoresSnapshot[fingerprint] ?? 0
        }
        return result
    }

    func snapshot() -> UsageStatisticsSnapshot {
        synchronized { archive.snapshot() }
    }

    /// Everything for the page Activity. Reading a year takes a moment, so it does not happen on the main thread.
    func loadHistory(completion: @escaping (_ history: ActivityHistory, _ names: [ActivityKey: String]) -> Void) {
        queue.async { [self] in
            let counts = archive.snapshot()
            var history = ActivityHistory(events: journal.events(), total: counts.totalActivationCount)
            var names: [ActivityKey: String] = [:]
            for app in counts.apps {
                if let key = ActivityKey(fingerprint: app.fingerprint) {
                    history.countsByApp[key] = app.activationCount
                    names[key] = app.displayName
                }
            }
            for day in counts.recentDays where day.activationCount > 0 {
                history.countsByDay[Int(day.date.timeIntervalSince1970 / 86_400)] = day.activationCount
            }
            DispatchQueue.main.async { completion(history, names) }
        }
    }

    private static func place(_ place: Place) -> ActivityEvent.Place? {
        ActivityKey(identifier: place.app).map {
            ActivityEvent.Place(app: $0, collection: place.collection.flatMap { ActivityKey(identifier: $0.uuidString) })
        }
    }

    /// Two names turned out to belong to the same app.
    private func rename(_ fingerprints: Set<String>, to fingerprint: String) {
        guard let name = ActivityKey(fingerprint: fingerprint) else {
            return
        }
        let others = Set(fingerprints.compactMap(ActivityKey.init(fingerprint:)))
        journal.change { event in
            var event = event
            if others.contains(event.place.app) {
                event.place.app = name
            }
            if let origin = event.origin, others.contains(origin.app) {
                event.origin?.app = name
            }
            return event
        }
    }

    func clear() {
        synchronized {
            pendingSave?.cancel()
            pendingSave = nil
            archive = UsageStatisticsArchive()
            syncSizingScoreCache()
            lastRecordedUptimeByFingerprint.removeAll()
            isDirty = true
            _ = persistIfNeeded()
            try? store.removeDamagedCopy()
            journal.clear()
        }
    }

    @discardableResult
    func removeStatistics(for rawKeys: [String]) -> Int {
        let fingerprints = Set(rawKeys.compactMap(UsageAppKey.fingerprint))
        guard !fingerprints.isEmpty else {
            return 0
        }

        return synchronized {
            let keys = Set(fingerprints.compactMap(ActivityKey.init(fingerprint:)))
            var countsByDay: [Int: Int] = [:]
            journal.change { event in
                guard !keys.contains(event.place.app) else {
                    countsByDay[event.day, default: 0] += 1
                    return nil
                }
                var event = event
                event.origin = event.origin.flatMap { keys.contains($0.app) ? nil : $0 }
                return event
            }
            let removedCount = archive.removeRecords(fingerprints: fingerprints, countsByDay: countsByDay)
            guard removedCount > 0 || !countsByDay.isEmpty else {
                return 0
            }
            syncSizingScoreCache()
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
            desktopCollectionsDebugLog("could not save usage statistics error=\(error.localizedDescription)", category: "Storage")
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

    private func syncSizingScoreCache() {
        var snapshot: [String: Int] = [:]
        snapshot.reserveCapacity(archive.recordsByFingerprint.count)
        for (fingerprint, record) in archive.recordsByFingerprint {
            snapshot[fingerprint] = record.sizingScore
        }
        scoreCacheLock.lock()
        sizingScoresByFingerprint = snapshot
        scoreCacheLock.unlock()
    }

    private func synchronized<T>(_ operation: () -> T) -> T {
        if DispatchQueue.getSpecific(key: queueKey) != nil {
            return operation()
        }
        return queue.sync(execute: operation)
    }
}
