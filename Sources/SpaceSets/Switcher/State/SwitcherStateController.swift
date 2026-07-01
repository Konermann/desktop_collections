import AppKit
import Foundation

final class SwitcherStateController {
private unowned let app: AppCoordinator

init(app: AppCoordinator) {
    self.app = app
}

func captureSwitcherPreviousApplication() {
    app.switcherCoordinator.previousApplication = app.switcherCoordinator.activationService.capturePreviousApplication()
}

func captureSwitcherAppOrderSnapshot() {
    app.switcherCoordinator.appOrderSnapshot = app.switcherCoordinator.activationService.captureAppOrderSnapshot()
}

func restoreSwitcherAppOrderSnapshot() {
    app.switcherCoordinator.activationService.restoreAppOrderSnapshot(app.switcherCoordinator.appOrderSnapshot)
}

func visibleApplicationProcessIDsInFrontToBackOrder() -> [pid_t] {
    app.switcherCoordinator.activationService.visibleApplicationProcessIDsInFrontToBackOrder()
}

func isSwitcherApplicationAssignedToEveryCollection(_ id: String) -> Bool {
    app.settingsService.isSwitcherApplicationAssignedToEveryCollection(
        id,
        everyCollectionKey: AppCoordinator.switcherEveryCollectionKey
    )
}

@discardableResult
func addSwitcherApplication(_ entry: SwitcherKnownApp, toCollectionKey collectionKey: String) -> Bool {
    do {
        return try app.settingsService.addSwitcherApplication(
            entry,
            toCollectionKey: collectionKey,
            everyCollectionKey: AppCoordinator.switcherEveryCollectionKey
        )
    } catch {
        return false
    }
}

func removeSwitcherApplication(id: String, fromCollectionKey collectionKey: String) -> SwitcherKnownApp? {
    do {
        return try app.settingsService.removeSwitcherApplication(
            id: id,
            fromCollectionKey: collectionKey,
            everyCollectionKey: AppCoordinator.switcherEveryCollectionKey
        )
    } catch {
        return nil
    }
}

func sortSwitcherKnownApps(_ lhs: SwitcherKnownApp, _ rhs: SwitcherKnownApp) -> Bool {
    SettingsService.sortSwitcherKnownApps(lhs, rhs)
}

func visibleApplicationProcessIDs() -> Set<pid_t> {
    app.switcherCoordinator.activationService.visibleApplicationProcessIDs()
}

func usageScore(for application: NSRunningApplication) -> TimeInterval {
    guard let key = usageKey(for: application) else {
        return 0
    }
    return app.switcherCoordinator.appUsageOrder[key] ?? 0
}

func usageScore(for item: SwitcherItem) -> TimeInterval {
    guard let key = usageKey(for: item) else {
        return 0
    }
    return app.switcherCoordinator.appUsageOrder[key] ?? 0
}

func usageKey(for application: NSRunningApplication) -> String? {
    app.switcherCoordinator.appIdentityLookupController.switcherAppIdentifier(for: application)
}

func usageKey(for item: SwitcherItem) -> String? {
    if let application = item.application {
        return usageKey(for: application)
    }
    return item.id
}
}
