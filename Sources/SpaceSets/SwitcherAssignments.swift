import AppKit
import Foundation

extension AppCoordinator {
func captureSwitcherPreviousApplication() {
    switcherPreviousApplication = switcherActivationService.capturePreviousApplication()
}

func captureSwitcherAppOrderSnapshot() {
    switcherAppOrderSnapshot = switcherActivationService.captureAppOrderSnapshot()
}

func restoreSwitcherAppOrderSnapshot() {
    switcherActivationService.restoreAppOrderSnapshot(switcherAppOrderSnapshot)
}

func visibleApplicationProcessIDsInFrontToBackOrder() -> [pid_t] {
    switcherActivationService.visibleApplicationProcessIDsInFrontToBackOrder()
}

func isSwitcherApplicationAssignedToEveryCollection(_ id: String) -> Bool {
    settingsService.isSwitcherApplicationAssignedToEveryCollection(
        id,
        everyCollectionKey: Self.switcherEveryCollectionKey
    )
}

@discardableResult
func addSwitcherApplication(_ entry: SwitcherKnownApp, toCollectionKey collectionKey: String) -> Bool {
    do {
        return try settingsService.addSwitcherApplication(
            entry,
            toCollectionKey: collectionKey,
            everyCollectionKey: Self.switcherEveryCollectionKey
        )
    } catch {
        return false
    }
}

func removeSwitcherApplication(id: String, fromCollectionKey collectionKey: String) -> SwitcherKnownApp? {
    do {
        return try settingsService.removeSwitcherApplication(
            id: id,
            fromCollectionKey: collectionKey,
            everyCollectionKey: Self.switcherEveryCollectionKey
        )
    } catch {
        return nil
    }
}

func sortSwitcherKnownApps(_ lhs: SwitcherKnownApp, _ rhs: SwitcherKnownApp) -> Bool {
    SettingsService.sortSwitcherKnownApps(lhs, rhs)
}

func visibleApplicationProcessIDs() -> Set<pid_t> {
    switcherActivationService.visibleApplicationProcessIDs()
}

func intValue(_ value: Any?) -> Int? {
    SwitcherActivationService.intValue(value)
}

func processIDValue(_ value: Any?) -> pid_t? {
    SwitcherActivationService.processIDValue(value)
}

func cgFloatValue(_ value: Any?) -> CGFloat? {
    SwitcherActivationService.cgFloatValue(value)
}

func usageScore(for application: NSRunningApplication) -> TimeInterval {
    guard let key = usageKey(for: application) else {
        return 0
    }
    return appUsageOrder[key] ?? 0
}

func usageScore(for item: SwitcherItem) -> TimeInterval {
    guard let key = usageKey(for: item) else {
        return 0
    }
    return appUsageOrder[key] ?? 0
}

func usageKey(for application: NSRunningApplication) -> String? {
    switcherAppIdentifier(for: application)
}

func usageKey(for item: SwitcherItem) -> String? {
    if let application = item.application {
        return usageKey(for: application)
    }
    return item.id
}
}
