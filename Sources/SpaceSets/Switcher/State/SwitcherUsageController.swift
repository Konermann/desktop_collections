import Foundation

final class SwitcherUsageController {
    private unowned let app: AppCoordinator
    private var lastRecordedAtByKey: [String: TimeInterval] = [:]
    private var pendingSave: DispatchWorkItem?

    init(app: AppCoordinator) {
        self.app = app
    }

    func recordUsage(for key: String, at time: TimeInterval) {
        guard app.switcherCoordinator.optionsController.isAdaptiveSizingEnabled else {
            return
        }
        let lastRecordedAt = lastRecordedAtByKey[key] ?? 0
        guard time - lastRecordedAt >= 1.5 else {
            return
        }

        lastRecordedAtByKey[key] = time
        app.settingsService.recordSwitcherAppUsage(for: key)
        scheduleSave()
    }

    func scale(for item: SwitcherItem, among items: [SwitcherItem]) -> CGFloat {
        guard app.switcherCoordinator.optionsController.isAdaptiveSizingEnabled else {
            return 1
        }
        let counts = app.settings.switcherAppUsageCounts ?? [:]
        let maximum = items.compactMap { usageKey(for: $0) }.map { counts[$0] ?? 0 }.max() ?? 0
        return SwitcherUsageSizingPolicy.scale(
            usageCount: usageKey(for: item).map { counts[$0] ?? 0 } ?? 0,
            maximumUsageCount: maximum
        )
    }

    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        app.saveSettings()
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.pendingSave = nil
            self?.app.saveSettings()
        }
        pendingSave = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: workItem)
    }

    private func usageKey(for item: SwitcherItem) -> String? {
        if let application = item.application {
            return app.switcherCoordinator.appIdentityLookupController.switcherAppIdentifier(
                for: application
            )
        }
        return item.id.isEmpty ? nil : item.id
    }
}
