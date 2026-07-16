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
        migrateLegacyUsageCountsIfNeeded()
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

    func scale(for item: SwitcherItem, among items: [SwitcherItem]) -> CGFloat {
        guard app.switcherCoordinator.optionsController.isAdaptiveSizingEnabled else {
            return 1
        }

        let itemKeys = items.compactMap(usageKey(for:))
        let scores = ledger.sizingScores(for: itemKeys)
        let maximum = itemKeys.map { scores[$0] ?? 0 }.max() ?? 0
        return SwitcherUsageSizingPolicy.scale(
            usageCount: usageKey(for: item).map { scores[$0] ?? 0 } ?? 0,
            maximumUsageCount: maximum,
            range: app.switcherCoordinator.optionsController.usageIconSizeRange
        )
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

    private func migrateLegacyUsageCountsIfNeeded() {
        guard let legacyCounts = app.settings.switcherAppUsageCounts,
              !legacyCounts.isEmpty else {
            return
        }

        if ledger.migrateLegacyCounts(legacyCounts, displayNames: legacyDisplayNames(for: legacyCounts.keys)) {
            app.settingsService.clearLegacySwitcherAppUsageCounts()
            app.saveSettings()
        }
    }

    private func legacyDisplayNames(for keys: Dictionary<String, Int>.Keys) -> [String: String] {
        var namesByID: [String: String] = [:]
        for entry in (app.settings.switcherCollectionApps ?? [:]).values.joined() {
            namesByID[entry.id] = app.settings.switcherAppDisplayNames?[entry.id] ?? entry.name
        }
        for entry in app.settings.switcherWindowPerCollectionApps ?? [] {
            namesByID[entry.id] = app.settings.switcherAppDisplayNames?[entry.id] ?? entry.name
        }
        for entry in app.settings.switcherBlocklist ?? [] {
            namesByID[entry.id] = app.settings.switcherAppDisplayNames?[entry.id] ?? entry.name
        }

        return Dictionary(uniqueKeysWithValues: keys.map { key in
            (key, namesByID[key] ?? UsageAppKey.fallbackDisplayName(for: key))
        })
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
