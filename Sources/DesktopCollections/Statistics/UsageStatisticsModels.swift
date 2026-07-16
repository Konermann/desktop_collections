import CryptoKit
import Foundation

enum UsageAppKey {
    static let maximumRawKeyBytes = 16_384
    static let maximumDisplayNameLength = 96
    private static let runtimeIdentifierPrefix = "__desktopcollections_runtime_pid__:"

    static func fingerprint(for rawKey: String) -> String? {
        let canonicalKey = canonicalRawKey(rawKey)
        guard !canonicalKey.isEmpty,
              canonicalKey.utf8.count <= maximumRawKeyBytes else {
            return nil
        }

        return SHA256.hash(data: Data(canonicalKey.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    static func isValidFingerprint(_ value: String) -> Bool {
        value.count == 64 && value.unicodeScalars.allSatisfy {
            (48...57).contains($0.value) || (97...102).contains($0.value)
        }
    }

    static func sanitizedDisplayName(_ value: String) -> String {
        let filteredScalars = value.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !CharacterSet.illegalCharacters.contains($0)
        }
        let collapsed = String(String.UnicodeScalarView(filteredScalars))
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let name = collapsed.isEmpty ? "Unknown App" : collapsed
        return String(name.prefix(maximumDisplayNameLength))
    }

    static func fallbackDisplayName(for rawKey: String) -> String {
        let canonicalKey = canonicalRawKey(rawKey)
        if canonicalKey.contains("/") {
            let component = URL(fileURLWithPath: canonicalKey).deletingPathExtension().lastPathComponent
            if !component.isEmpty {
                return sanitizedDisplayName(component)
            }
        }

        let component = canonicalKey.split(separator: ".").last.map(String.init) ?? canonicalKey
        return sanitizedDisplayName(component)
    }

    private static func canonicalRawKey(_ rawKey: String) -> String {
        guard rawKey.hasPrefix(runtimeIdentifierPrefix) else {
            return rawKey
        }
        let remainder = rawKey.dropFirst(runtimeIdentifierPrefix.count)
        guard let separator = remainder.firstIndex(of: ":") else {
            return rawKey
        }
        let stableKey = remainder[remainder.index(after: separator)...]
        return stableKey.isEmpty ? rawKey : String(stableKey)
    }
}

struct UsageStatisticsRecord: Codable, Equatable {
    var displayName: String
    var sizingScore: Int
    var activationCount: Int
    var lastUsedAt: Date
}

struct UsageStatisticsAppItem: Equatable {
    let fingerprint: String
    let displayName: String
    let activationCount: Int
    let sizingScore: Int
    let lastUsedAt: Date
}

struct UsageStatisticsDayItem: Equatable {
    let date: Date
    let activationCount: Int
}

struct UsageStatisticsSnapshot: Equatable {
    let totalActivationCount: Int
    let trackedAppCount: Int
    let lastUsedAt: Date?
    let topApps: [UsageStatisticsAppItem]
    let recentDays: [UsageStatisticsDayItem]

    static let empty = UsageStatisticsSnapshot(
        totalActivationCount: 0,
        trackedAppCount: 0,
        lastUsedAt: nil,
        topApps: [],
        recentDays: []
    )
}

struct UsageStatisticsArchive: Codable, Equatable {
    static let currentSchemaVersion = 1
    static let maximumDailyBuckets = 30
    static let maximumActivationCount = 1_000_000_000

    var schemaVersion = currentSchemaVersion
    var didMigrateLegacySettings = false
    var lifetimeActivationCount = 0
    var recordsByFingerprint: [String: UsageStatisticsRecord] = [:]
    var dailyActivationCounts: [String: Int] = [:]

    @discardableResult
    mutating func mergeRecords(
        from sourceFingerprints: Set<String>,
        into targetFingerprint: String,
        displayName: String
    ) -> Bool {
        guard UsageAppKey.isValidFingerprint(targetFingerprint) else {
            return false
        }

        let sources = sourceFingerprints.subtracting([targetFingerprint])
        guard sources.contains(where: { recordsByFingerprint[$0] != nil }) else {
            return false
        }

        let sourceRecords = sources.compactMap { recordsByFingerprint.removeValue(forKey: $0) }
        let allRecords = [recordsByFingerprint[targetFingerprint]].compactMap { $0 } + sourceRecords
        guard let latestDate = allRecords.map(\.lastUsedAt).max() else {
            return false
        }
        let count = allRecords.reduce(0) { partial, record in
            min(partial + record.activationCount, Self.maximumActivationCount)
        }
        recordsByFingerprint[targetFingerprint] = UsageStatisticsRecord(
            displayName: UsageAppKey.sanitizedDisplayName(displayName),
            sizingScore: allRecords.map(\.sizingScore).max() ?? 1,
            activationCount: count,
            lastUsedAt: latestDate
        )
        return true
    }

    @discardableResult
    mutating func removeRecords(fingerprints: Set<String>) -> Int {
        let validFingerprints = fingerprints.filter(UsageAppKey.isValidFingerprint)
        var removedCount = 0
        for fingerprint in validFingerprints where recordsByFingerprint.removeValue(forKey: fingerprint) != nil {
            removedCount += 1
        }
        return removedCount
    }

    mutating func record(fingerprint: String, displayName: String, at date: Date) {
        guard UsageAppKey.isValidFingerprint(fingerprint) else {
            return
        }

        let safeDate = Self.validDate(date, now: Date())
        var record = recordsByFingerprint[fingerprint] ?? UsageStatisticsRecord(
            displayName: UsageAppKey.sanitizedDisplayName(displayName),
            sizingScore: 0,
            activationCount: 0,
            lastUsedAt: safeDate
        )
        record.displayName = UsageAppKey.sanitizedDisplayName(displayName)
        record.sizingScore = min(record.sizingScore + 1, SwitcherUsageSizingPolicy.countDecayThreshold)
        record.activationCount = min(record.activationCount + 1, Self.maximumActivationCount)
        record.lastUsedAt = safeDate
        recordsByFingerprint[fingerprint] = record
        lifetimeActivationCount = min(lifetimeActivationCount + 1, Self.maximumActivationCount)

        if recordsByFingerprint.values.map(\.sizingScore).max() ?? 0 >= SwitcherUsageSizingPolicy.countDecayThreshold {
            recordsByFingerprint = recordsByFingerprint.mapValues { existing in
                var updated = existing
                updated.sizingScore = max(1, existing.sizingScore / 2)
                return updated
            }
        }

        let dayKey = Self.utcDayKey(for: safeDate)
        dailyActivationCounts[dayKey] = min(
            (dailyActivationCounts[dayKey] ?? 0) + 1,
            Self.maximumActivationCount
        )
        normalize(now: safeDate)
    }

    mutating func migrateLegacyCounts(_ counts: [String: Int], displayNames: [String: String], at date: Date) {
        guard !didMigrateLegacySettings else {
            return
        }

        var migratedTotal = 0
        for (rawKey, rawCount) in counts {
            guard let fingerprint = UsageAppKey.fingerprint(for: rawKey) else {
                continue
            }
            let count = min(max(rawCount, 0), Self.maximumActivationCount)
            guard count > 0 else {
                continue
            }
            let name = displayNames[rawKey] ?? UsageAppKey.fallbackDisplayName(for: rawKey)
            recordsByFingerprint[fingerprint] = UsageStatisticsRecord(
                displayName: UsageAppKey.sanitizedDisplayName(name),
                sizingScore: min(count, SwitcherUsageSizingPolicy.countDecayThreshold - 1),
                activationCount: count,
                lastUsedAt: date
            )
            migratedTotal = min(migratedTotal + count, Self.maximumActivationCount)
        }
        lifetimeActivationCount = max(lifetimeActivationCount, migratedTotal)
        didMigrateLegacySettings = true
        normalize(now: date)
    }

    mutating func normalize(now: Date = Date()) {
        let safeNow = Self.validDate(now, now: Date())
        recordsByFingerprint = recordsByFingerprint.compactMapValues { record in
            guard record.activationCount > 0 else {
                return nil
            }
            return UsageStatisticsRecord(
                displayName: UsageAppKey.sanitizedDisplayName(record.displayName),
                sizingScore: min(max(record.sizingScore, 1), SwitcherUsageSizingPolicy.countDecayThreshold - 1),
                activationCount: min(max(record.activationCount, 1), Self.maximumActivationCount),
                lastUsedAt: Self.validDate(record.lastUsedAt, now: safeNow)
            )
        }
        recordsByFingerprint = Dictionary(uniqueKeysWithValues: recordsByFingerprint
            .filter { UsageAppKey.isValidFingerprint($0.key) }
            .sorted(by: Self.shouldRetainBefore)
            .prefix(SwitcherUsageSizingPolicy.maximumTrackedApps)
            .map { ($0.key, $0.value) })

        let currentDay = Self.utcDayNumber(for: safeNow)
        dailyActivationCounts = dailyActivationCounts.filter { key, value in
            guard let day = Int(key) else {
                return false
            }
            return value > 0 && day >= currentDay - Self.maximumDailyBuckets + 1 && day <= currentDay + 1
        }.mapValues { min($0, Self.maximumActivationCount) }
        let retainedTotal = recordsByFingerprint.values.reduce(0) { partial, record in
            min(partial + record.activationCount, Self.maximumActivationCount)
        }
        lifetimeActivationCount = min(max(lifetimeActivationCount, retainedTotal), Self.maximumActivationCount)
        schemaVersion = Self.currentSchemaVersion
    }

    func snapshot(
        now: Date = Date(),
        recentDayCount: Int = 14,
        topAppLimit: Int = 10,
        displayNameOverrides: [String: String] = [:]
    ) -> UsageStatisticsSnapshot {
        let sortedRecords = recordsByFingerprint.sorted { lhs, rhs in
            if lhs.value.activationCount != rhs.value.activationCount {
                return lhs.value.activationCount > rhs.value.activationCount
            }
            if lhs.value.lastUsedAt != rhs.value.lastUsedAt {
                return lhs.value.lastUsedAt > rhs.value.lastUsedAt
            }
            return lhs.value.displayName.localizedStandardCompare(rhs.value.displayName) == .orderedAscending
        }
        let topApps = sortedRecords.prefix(max(topAppLimit, 0)).map { fingerprint, record in
            UsageStatisticsAppItem(
                fingerprint: fingerprint,
                displayName: displayNameOverrides[fingerprint] ?? record.displayName,
                activationCount: record.activationCount,
                sizingScore: record.sizingScore,
                lastUsedAt: record.lastUsedAt
            )
        }
        let dayCount = min(max(recentDayCount, 0), Self.maximumDailyBuckets)
        let currentDay = Self.utcDayNumber(for: now)
        let days = (0..<dayCount).reversed().map { offset in
            let day = currentDay - offset
            return UsageStatisticsDayItem(
                date: Date(timeIntervalSince1970: TimeInterval(day) * 86_400),
                activationCount: dailyActivationCounts[String(day)] ?? 0
            )
        }
        return UsageStatisticsSnapshot(
            totalActivationCount: lifetimeActivationCount,
            trackedAppCount: recordsByFingerprint.count,
            lastUsedAt: recordsByFingerprint.values.map(\.lastUsedAt).max(),
            topApps: topApps,
            recentDays: days
        )
    }

    private static func shouldRetainBefore(
        _ lhs: Dictionary<String, UsageStatisticsRecord>.Element,
        _ rhs: Dictionary<String, UsageStatisticsRecord>.Element
    ) -> Bool {
        if lhs.value.lastUsedAt != rhs.value.lastUsedAt {
            return lhs.value.lastUsedAt > rhs.value.lastUsedAt
        }
        if lhs.value.activationCount != rhs.value.activationCount {
            return lhs.value.activationCount > rhs.value.activationCount
        }
        return lhs.key < rhs.key
    }

    private static func utcDayNumber(for date: Date) -> Int {
        Int(floor(date.timeIntervalSince1970 / 86_400))
    }

    private static func utcDayKey(for date: Date) -> String {
        String(utcDayNumber(for: date))
    }

    private static func validDate(_ date: Date, now: Date) -> Date {
        let earliest = Date(timeIntervalSince1970: 0)
        let latest = now.addingTimeInterval(86_400)
        guard date >= earliest else {
            return earliest
        }
        return min(date, latest)
    }
}
