import AppKit
import Foundation

final class SessionLifecycleController {
    private static let screenLockedNotification = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlockedNotification = Notification.Name("com.apple.screenIsUnlocked")
    private static let accessibilityChangedNotification = Notification.Name("com.apple.accessibility.api")

    private unowned let app: AppCoordinator
    private var isScreenLocked = false
    private var isAsleep = false
    /// Waking up shows the lock screen first, so both have to end before anything runs again.
    var isSessionLocked: Bool {
        isScreenLocked || isAsleep
    }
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
                self?.isScreenLocked = true
                self?.handleSessionLocked(reason: "screen locked")
            }
        )
        distributedObservers.append(
            distributed.addObserver(
                forName: Self.screenUnlockedNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.isScreenLocked = false
                self?.handleSessionUnlocked(reason: "screen unlocked")
            }
        )

        distributedObservers.append(
            distributed.addObserver(
                forName: Self.accessibilityChangedNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                // The new permission takes effect shortly after the notification.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self?.app.hotKeyCoordinator.installCollectionShortcuts()
                }
            }
        )

        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            workspace.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.isAsleep = true
                self?.handleSessionLocked(reason: "system sleep")
            }
        )
        workspaceObservers.append(
            workspace.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.isAsleep = false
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
        isScreenLocked = false
        isAsleep = false
    }

    /// If a notification gets lost, links would wait forever. So each link asks macOS again.
    func confirmSessionIsLocked() -> Bool {
        guard isSessionLocked, !Self.isScreenLockedNow() else {
            return isSessionLocked
        }
        isScreenLocked = false
        isAsleep = false
        handleSessionUnlocked(reason: "a missed unlock")
        return false
    }

    private static func isScreenLockedNow() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    private func handleSessionLocked(reason: String) {
        app.switcherCoordinator.transitionController.cancel()
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.activationController.hideWindowSwitcher(restoreCollection: false)
        }
        app.switcherCoordinator.placementSnapshotController.pauseForSystemState()
        desktopCollectionsDebugLog("paused runtime for \(reason)", category: "Lifecycle")
    }

    private func handleSessionUnlocked(reason: String) {
        guard !isSessionLocked else {
            return
        }
        app.updateDesktopSpaceMap()
        app.switcherCoordinator.placementSnapshotController.resumeFromSystemState()
        app.incomingURLCoordinator.resumePendingAfterUnlock()
        desktopCollectionsDebugLog("resumed runtime after \(reason)", category: "Lifecycle")
    }

    private func handleApplicationInventoryChanged() {
        guard !isSessionLocked else {
            return
        }
        app.switcherCoordinator.settingsAppSnapshotController.schedulePreload()
        app.switcherCoordinator.preparation.contentDidChange()
        app.switcherCoordinator.placementSnapshotController.scheduleRefresh(after: 0.4)
    }

    private func handleActiveSpaceChanged() {
        app.updateDesktopSpaceMap()
        guard !isSessionLocked, app.isConsentedRuntimeActive else {
            return
        }
        app.switcherCoordinator.placementSnapshotController.scheduleRefresh(after: 0.25)
    }
}
