import AppKit

final class SwitcherUsageController {
    /// The collection in which somebody has chosen an app, and the app they came from.
    struct Choice {
        fileprivate let collection: UUID?
        fileprivate let origin: UsageStatisticsLedger.Place?
    }

    private unowned let app: AppCoordinator
    private let ledger: UsageStatisticsLedger
    /// Where the user was before the switcher or a link brought them somewhere else.
    private var origin: UsageStatisticsLedger.Place?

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

    /// Keep it for an app that has to start first. Until it is there, somebody can already be elsewhere.
    var currentChoice: Choice {
        Choice(collection: app.settings.selectedConfigurationID, origin: origin)
    }

    func recordUsage(for key: String, displayName: String, relatedKeys: [String] = [], choice: Choice? = nil) {
        guard isTrackingEnabled else {
            return
        }
        let made = choice ?? currentChoice
        ledger.recordUsage(
            for: key,
            displayName: displayName,
            relatedRawKeys: relatedKeys,
            collection: made.collection,
            origin: made.origin
        )
        if choice == nil {
            origin = nil
        }
    }

    /// Call it before anything changes on the screen.
    func leave(_ application: NSRunningApplication?) {
        origin = isTrackingEnabled ? application.flatMap(identifier(of:)).map {
            UsageStatisticsLedger.Place(app: $0, collection: app.settings.selectedConfigurationID)
        } : nil
    }

    /// The same name as for an app that is opened. Hidden apps appear nowhere, so they have none.
    private func identifier(of application: NSRunningApplication) -> String? {
        let switcher = app.switcherCoordinator
        let processID = application.facts.processID
        for items in switcher.rows.map(\.items) + [switcher.everywhereItems, switcher.searchOnlyItems] {
            if let item = items.first(where: { $0.application?.facts.processID == processID }), !item.id.isEmpty {
                return item.id
            }
        }
        let lookup = switcher.appIdentityLookupController
        let hidden = Set(lookup.currentSwitcherBlocklist.map(\.id))
        guard application.activationPolicy == .regular,
              hidden.isDisjoint(with: lookup.switcherAppIdentifiers(for: application)) else {
            return nil
        }
        return lookup.switcherAppIdentifier(for: application)
    }

    func loadHistory(completion: @escaping (ActivityHistory, [ActivityKey: String]) -> Void) {
        ledger.loadHistory(completion: completion)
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
