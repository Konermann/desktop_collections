import SwiftUI

/// What the page "Activity" shows.
final class UsageStatisticsController: ObservableObject {
    struct AppRow: Identifiable {
        let id: String
        let name: String
        let icon: NSImage
        let count: Int
        let lastUsedAt: Date
    }

    private unowned let app: AppCoordinator
    @Published private(set) var isRecording = false
    @Published private(set) var statistics = UsageStatisticsSnapshot.empty
    @Published private(set) var apps: [AppRow] = []

    init(app: AppCoordinator) {
        self.app = app
    }

    func refresh() {
        let knownApps = app.appSettingsController.knownApps()
        let names = knownApps.map { ($0.entry.id, $0.name) }
        isRecording = app.switcherCoordinator.usageController.isTrackingEnabled
        statistics = app.switcherCoordinator.usageController.statisticsSnapshot(
            displayNamesByRawKey: Dictionary(names) { first, _ in first }
        )

        let keys = knownApps.compactMap { known in
            UsageAppKey.fingerprint(for: known.entry.id).map { ($0, known) }
        }
        let appsByKey = Dictionary(keys) { first, _ in first }
        apps = statistics.topApps.map { item in
            AppRow(
                id: item.fingerprint,
                name: item.displayName,
                icon: appsByKey[item.fingerprint]?.icon() ?? NSImage(named: NSImage.applicationIconName) ?? NSImage(),
                count: item.activationCount,
                lastUsedAt: item.lastUsedAt
            )
        }
    }

    func setRecording(_ isOn: Bool) {
        app.settingsService.setSwitcherUsageTrackingEnabled(isOn)
        app.saveSettings()
        if !isOn {
            app.switcherCoordinator.usageController.flush()
        }
        refresh()
        app.logChange("Count how often you open each app: \(isOn ? "on" : "off").")
    }

    func askToClear() {
        let question = Question(
            title: "Clear the statistics?",
            losses: ["All counts of the apps you have opened"],
            keeps: ["Your collections and settings"],
            answers: ["Clear Statistics"]
        )
        question.ask(on: app.window) { [weak self] _ in
            guard let self else {
                return
            }
            app.switcherCoordinator.usageController.clearStatistics()
            refresh()
            app.logChange("Cleared the statistics.")
        }
    }
}
