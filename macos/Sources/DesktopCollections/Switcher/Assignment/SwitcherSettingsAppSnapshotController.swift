import AppKit
import Foundation

struct SwitcherSettingsAppSnapshot {
    var applicationSignature: [String]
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

    func snapshot(forceRefresh: Bool = false) -> SwitcherSettingsAppSnapshot {
        let applications = app.switcherCoordinator.discoveryController.baseRunningSwitcherApplications()
        let signature = applicationSignature(for: applications)
        if !forceRefresh,
           let cachedSnapshot,
           cachedSnapshot.applicationSignature == signature {
            return cachedSnapshot
        }

        let snapshot = SwitcherSettingsAppSnapshot(
            applicationSignature: signature,
            runningRecords: app.switcherCoordinator.discoveryController.makeSwitcherRunningAppRecords(
                from: applications
            )
        )
        cachedSnapshot = snapshot
        return snapshot
    }

    private func applicationSignature(for applications: [NSRunningApplication]) -> [String] {
        applications.map { application in
            [
                String(application.processIdentifier),
                application.bundleIdentifier ?? "",
                application.bundleURL?.standardizedFileURL.path ?? ""
            ].joined(separator: ":")
        }.sorted()
    }
}
