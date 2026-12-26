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
        guard let window = app.window else {
            return
        }
        let alert = NSAlert()
        alert.messageText = "Clear the statistics?"
        alert.informativeText = "This deletes all counts for good."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else {
                return
            }
            app.switcherCoordinator.usageController.clearStatistics()
            refresh()
            app.logChange("Cleared the statistics.")
        }
    }
}
