import AppKit
import Foundation

final class SessionLifecycleController {
    private static let screenLockedNotification = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlockedNotification = Notification.Name("com.apple.screenIsUnlocked")

    private unowned let app: AppCoordinator
    private(set) var isSessionLocked = false
    private var distributedObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    init(app: AppCoordinator) {
        self.app = app
    }

    func start() {
        guard distributedObservers.isEmpty && workspaceObservers.isEmpty else {
            return
        }

        let distributed = DistributedNotificationCenter.default()
        distributedObservers.append(
            distributed.addObserver(
                forName: Self.screenLockedNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleSessionLocked(reason: "screen locked")
            }
        )
        distributedObservers.append(
            distributed.addObserver(
                forName: Self.screenUnlockedNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleSessionUnlocked(reason: "screen unlocked")
            }
        )

        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            workspace.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleSessionLocked(reason: "system sleep")
            }
        )
        workspaceObservers.append(
            workspace.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleSessionUnlocked(reason: "system wake")
            }
        )
        workspaceObservers.append(
            workspace.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleApplicationInventoryChanged()
            }
        )
        workspaceObservers.append(
            workspace.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleApplicationInventoryChanged()
            }
        )
        workspaceObservers.append(
            workspace.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.handleActiveSpaceChanged()
            }
        )
    }

    func stop() {
        let distributed = DistributedNotificationCenter.default()
        for observer in distributedObservers {
            distributed.removeObserver(observer)
        }
        distributedObservers.removeAll()

        let workspace = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            workspace.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        isSessionLocked = false
    }

    private func handleSessionLocked(reason: String) {
        isSessionLocked = true
        app.switcherCoordinator.transitionController.cancel()
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: false)
        }
        app.switcherCoordinator.placementSnapshotController.pauseForSystemState()
        desktopCollectionsDebugLog("paused runtime for \(reason)", category: "Lifecycle")
    }

    private func handleSessionUnlocked(reason: String) {
        isSessionLocked = false
        app.spaceService.observeCurrentSpaces()
        app.switcherCoordinator.placementSnapshotController.resumeFromSystemState()
        app.incomingURLCoordinator.resumePendingAfterUnlock()
        desktopCollectionsDebugLog("resumed runtime after \(reason)", category: "Lifecycle")
    }

    private func handleApplicationInventoryChanged() {
        guard !isSessionLocked else {
            return
        }
        app.switcherCoordinator.settingsAppSnapshotController.schedulePreload()
        app.switcherCoordinator.placementSnapshotController.scheduleRefresh(after: 0.4)
    }

    private func handleActiveSpaceChanged() {
        app.spaceService.observeCurrentSpaces()
        guard !isSessionLocked, app.isConsentedRuntimeActive else {
            return
        }
        app.switcherCoordinator.placementSnapshotController.scheduleRefresh(after: 0.25)
    }
}
