import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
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
    (settings.switcherCollectionApps?[Self.switcherEveryCollectionKey] ?? []).contains { $0.id == id }
}

@discardableResult
func addSwitcherApplication(_ entry: SwitcherKnownApp, toCollectionKey collectionKey: String) -> Bool {
    let validCollectionIDs = Set(settings.configurations.map { $0.id.uuidString })
    guard collectionKey == Self.switcherEveryCollectionKey || validCollectionIDs.contains(collectionKey) else {
        return false
    }

    var collectionApps = settings.switcherCollectionApps ?? [:]
    var knownByID: [String: SwitcherKnownApp] = [:]
    for knownApp in collectionApps[collectionKey] ?? [] {
        knownByID[knownApp.id] = knownApp
    }

    guard knownByID[entry.id] != entry else {
        return false
    }

    knownByID[entry.id] = entry
    collectionApps[collectionKey] = knownByID.values.sorted(by: sortSwitcherKnownApps)
    if collectionKey == Self.switcherEveryCollectionKey {
        for key in validCollectionIDs {
            guard var entries = collectionApps[key] else {
                continue
            }
            entries.removeAll { $0.id == entry.id }
            if entries.isEmpty {
                collectionApps.removeValue(forKey: key)
            } else {
                collectionApps[key] = entries.sorted(by: sortSwitcherKnownApps)
            }
        }
    }
    settings.switcherCollectionApps = collectionApps
    settings.switcherCollectionAppsAreManual = true
    return true
}

func removeSwitcherApplication(id: String, fromCollectionKey collectionKey: String) -> SwitcherKnownApp? {
    let validCollectionIDs = Set(settings.configurations.map { $0.id.uuidString })
    guard collectionKey == Self.switcherEveryCollectionKey || validCollectionIDs.contains(collectionKey) else {
        return nil
    }

    var collectionApps = settings.switcherCollectionApps ?? [:]
    guard var entries = collectionApps[collectionKey],
          let removedEntry = entries.first(where: { $0.id == id }) else {
        return nil
    }

    entries.removeAll { $0.id == id }
    if entries.isEmpty {
        collectionApps.removeValue(forKey: collectionKey)
    } else {
        collectionApps[collectionKey] = entries.sorted(by: sortSwitcherKnownApps)
    }
    settings.switcherCollectionApps = collectionApps.isEmpty ? nil : collectionApps
    settings.switcherCollectionAppsAreManual = true
    return removedEntry
}

func sortSwitcherKnownApps(_ lhs: SwitcherKnownApp, _ rhs: SwitcherKnownApp) -> Bool {
    lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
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
