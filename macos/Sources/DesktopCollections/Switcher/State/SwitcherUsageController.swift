import Foundation

final class SwitcherUsageController {
    private unowned let app: AppCoordinator
    private let ledger: UsageStatisticsLedger

    init(app: AppCoordinator) {
        self.app = app
        let statisticsURL = app.settingsService.settingsURL
            .deletingLastPathComponent()
            .appendingPathComponent("usage-statistics.json")
        ledger = UsageStatisticsLedger(store: UsageStatisticsStore(url: statisticsURL))
    }

    var isTrackingEnabled: Bool {
        app.settings.switcherUsageTrackingEnabled ?? true
    }

    func recordUsage(for key: String, displayName: String, relatedKeys: [String] = []) {
        guard isTrackingEnabled else {
            return
        }
        ledger.recordUsage(for: key, displayName: displayName, relatedRawKeys: relatedKeys)
    }

    func scales(for items: [SwitcherItem]) -> [CGFloat] {
        guard app.switcherCoordinator.optionsController.isAdaptiveSizingEnabled else {
            return Array(repeating: 1, count: items.count)
        }

        let itemKeys = items.map(usageKey(for:))
        let uniqueKeys = Array(Set(itemKeys.compactMap { $0 }))
        let scores = ledger.sizingScores(for: uniqueKeys)
        return SwitcherUsageSizingPolicy.scales(
            usageCounts: itemKeys.map { key in
                key.map { scores[$0] ?? 0 } ?? 0
            },
            range: app.switcherCoordinator.optionsController.usageIconSizeRange
        )
    }

    func scalesByRow(_ rowsItems: [[SwitcherItem]]) -> [[CGFloat]] {
        guard app.switcherCoordinator.optionsController.isAdaptiveSizingEnabled else {
            return rowsItems.map { Array(repeating: 1, count: $0.count) }
        }

        let range = app.switcherCoordinator.optionsController.usageIconSizeRange
        var keysByRow: [[String?]] = []
        keysByRow.reserveCapacity(rowsItems.count)
        var uniqueKeys: Set<String> = []
        for items in rowsItems {
            let keys = items.map(usageKey(for:))
            keysByRow.append(keys)
            for case let key? in keys {
                uniqueKeys.insert(key)
            }
        }
        let scores = ledger.sizingScores(for: Array(uniqueKeys))
        return keysByRow.map { keys in
            SwitcherUsageSizingPolicy.scales(
                usageCounts: keys.map { key in
                    key.map { scores[$0] ?? 0 } ?? 0
                },
                range: range
            )
        }
    }

    func statisticsSnapshot(displayNamesByRawKey: [String: String] = [:]) -> UsageStatisticsSnapshot {
        ledger.snapshot(displayNamesByRawKey: displayNamesByRawKey)
    }

    func clearStatistics() {
        ledger.clear()
    }

    @discardableResult
    func removeStatistics(forAppIDs appIDs: [String]) -> Int {
        ledger.removeStatistics(for: appIDs)
    }

    func flush() {
        ledger.flush()
    }

    private func usageKey(for item: SwitcherItem) -> String? {
        if !item.id.isEmpty {
            return item.id
        }
        if let application = item.application {
            return app.switcherCoordinator.appIdentityLookupController.switcherAppIdentifier(
                for: application
            )
        }
        return nil
    }
}
