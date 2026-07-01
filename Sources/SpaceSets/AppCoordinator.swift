import AppKit
import Foundation

final class AppCoordinator {
    private unowned let appDelegate: AppDelegate

    init(appDelegate: AppDelegate) {
        self.appDelegate = appDelegate
    }

    func applicationDidFinishLaunching() {
        NSApp.setActivationPolicy(.accessory)
        appDelegate.buildMenu()
        appDelegate.buildStatusItem()
        appDelegate.reloadDisplays(refreshSpaceCache: false)
        appDelegate.settingsService.load(displays: appDelegate.displays)
        appDelegate.spacesAPI.missionControlWaitTime =
            appDelegate.settings.spacesMissionControlWaitTime ?? appDelegate.spacesAPI.missionControlWaitTime
        appDelegate.saveSettings()
        appDelegate.installHotKeyMonitors()
        appDelegate.installApplicationActivationObserver()
        appDelegate.installScreenParametersObserver()
        appDelegate.ensureStartAtLoginEnabled()
        SpaceSwitcher.requestAccessibilityPrompt()
        DispatchQueue.main.async { [weak appDelegate] in
            appDelegate?.refreshDesktopSpaceCache()
        }
        spacesetsDebugLog("application did finish launching", category: "Lifecycle")
    }

    func applicationWillTerminate() {
        appDelegate.stopSpacesWatcher()
        if let screenParametersObserver = appDelegate.screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
            appDelegate.screenParametersObserver = nil
        }
        if let settingsWindowMouseMonitor = appDelegate.settingsUI.settingsWindowMouseMonitor {
            NSEvent.removeMonitor(settingsWindowMouseMonitor)
            appDelegate.settingsUI.settingsWindowMouseMonitor = nil
        }
        NSWorkspace.shared.notificationCenter.removeObserver(appDelegate)
        appDelegate.removeHotKeyMonitors()
    }
}
