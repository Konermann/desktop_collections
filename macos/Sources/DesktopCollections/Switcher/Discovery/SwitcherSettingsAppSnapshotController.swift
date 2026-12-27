import AppKit
import Foundation

struct SwitcherSettingsAppSnapshot {
    var applications: [NSRunningApplication]
    var chosenPaths: Set<String>
    var runningRecords: [SwitcherRunningAppRecord]
}

final class SwitcherSettingsAppSnapshotController {
    private unowned let app: AppCoordinator
    private var cachedSnapshot: SwitcherSettingsAppSnapshot?

    init(app: AppCoordinator) {
        self.app = app
    }

    func schedulePreload() {
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }
            DesktopCollectionsProfiler.measure("SwitcherSettings.preloadApps", thresholdMs: 5) {
                _ = self.snapshot()
            }
        }
    }

    func invalidate() {
        cachedSnapshot = nil
    }

    func snapshot(forceRefresh: Bool = false) -> SwitcherSettingsAppSnapshot {
        let discovery = app.switcherCoordinator.discoveryController
        if forceRefresh {
            discovery.runningApplications.refresh()
        }
        let applications = discovery.runningApplications.current()
        let chosenPaths = discovery.chosenApplicationPaths().chosen
        if !forceRefresh,
           let cachedSnapshot,
           cachedSnapshot.applications.elementsEqual(applications, by: ===),
           cachedSnapshot.chosenPaths == chosenPaths {
            return cachedSnapshot
        }

        let snapshot = SwitcherSettingsAppSnapshot(
            applications: applications,
            chosenPaths: chosenPaths,
            runningRecords: discovery.makeSwitcherRunningAppRecords(from: applications)
        )
        cachedSnapshot = snapshot
        return snapshot
    }
}
