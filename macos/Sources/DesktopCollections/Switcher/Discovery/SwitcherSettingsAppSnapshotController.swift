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

    func invalidate() {
        cachedSnapshot = nil
    }

    func snapshot(forceRefresh: Bool = false) -> SwitcherSettingsAppSnapshot {
        let regularApplications = app.switcherCoordinator.discoveryController.regularApplications
        if forceRefresh {
            regularApplications.refresh()
        }
        let applications = regularApplications.current()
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
            "\(application.processIdentifier):\(application.bundleIdentifier ?? ""):\(application.bundleURL?.path ?? "")"
        }.sorted()
    }
}
