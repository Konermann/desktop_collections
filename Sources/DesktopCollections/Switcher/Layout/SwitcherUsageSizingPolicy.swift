import Foundation

enum SwitcherUsageSizingPolicy {
    static let maximumTrackedApps = 256
    static let countDecayThreshold = 1_000

    static func scale(
        usageCount: Int,
        maximumUsageCount: Int,
        range: SwitcherIconSizeRange = .defaultUsage
    ) -> CGFloat {
        guard maximumUsageCount > 0 else {
            return 1
        }
        let normalizedRange = range.normalized(for: .usage)
        let minimumScale = CGFloat(normalizedRange.minimum)
        let maximumScale = CGFloat(normalizedRange.maximum)
        let count = max(0, usageCount)
        let comparisonMaximum = max(maximumUsageCount, 10)
        let normalized = CGFloat(log1p(Double(count)) / log1p(Double(comparisonMaximum)))
        return min(
            maximumScale,
            maximumScale - (maximumScale - minimumScale) * (1 - normalized)
        )
    }

    static func scales(
        usageCounts: [Int],
        range: SwitcherIconSizeRange = .defaultUsage
    ) -> [CGFloat] {
        let maximumUsageCount = usageCounts.max() ?? 0
        return usageCounts.map { usageCount in
            scale(
                usageCount: usageCount,
                maximumUsageCount: maximumUsageCount,
                range: range
            )
        }
    }

    static func recordingUsage(for key: String, in counts: [String: Int]) -> [String: Int] {
        guard !key.isEmpty else {
            return counts
        }

        var updated = counts
        updated[key, default: 0] += 1
        if updated.values.max() ?? 0 >= countDecayThreshold {
            updated = updated.mapValues { max(1, $0 / 2) }
        }
        if updated.count > maximumTrackedApps {
            let retained = updated
                .sorted { lhs, rhs in
                    lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value > rhs.value
                }
                .prefix(maximumTrackedApps)
            updated = Dictionary(uniqueKeysWithValues: retained.map { ($0.key, $0.value) })
        }
        return updated
    }
}
