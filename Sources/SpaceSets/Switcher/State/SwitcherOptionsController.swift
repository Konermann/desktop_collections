import AppKit
import Foundation

final class SwitcherOptionsController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    var isAutoHighlightEnabled: Bool {
        app.settings.switcherAutoHighlight ?? false
    }

    var shouldApplyCollectionWhileBrowsing: Bool {
        app.settings.switcherApplyCollectionWhileBrowsing ?? false
    }

    var currentEverywhereAppsDisplayMode: SwitcherEverywhereAppsDisplayMode {
        if let mode = app.settings.switcherEverywhereAppsDisplayMode {
            return mode
        }

        return (app.settings.switcherHideEveryCollectionAppsInViewer ?? true) ?
            .hidden :
            .mergedIntoCollections
    }

    var shouldReopenRunningAppsWithoutWindows: Bool {
        app.settings.switcherReopenRunningAppsWithoutWindows ?? true
    }

    var isAdaptiveSizingEnabled: Bool {
        app.settings.switcherAdaptiveAppSizing ?? true
    }

    var shouldConnectQuickAccessDuplicates: Bool {
        app.settings.switcherConnectQuickAccessDuplicates ?? true
    }

    @objc func toggleAutoHighlight(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.autoHighlightSwitch?.state == .on
        app.settingsService.setSwitcherAutoHighlight(isEnabled)
        app.saveSettings()
        if !isEnabled {
            app.switcherCoordinator.previewedApplication = nil
        }
        app.setStatus(isEnabled ? "Auto highlight enabled." : "Auto highlight disabled.")
    }

    @objc func toggleApplyCollectionWhileBrowsing(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch?.state == .on
        app.settingsService.setSwitcherApplyCollectionWhileBrowsing(isEnabled)
        app.saveSettings()
        app.setStatus(isEnabled ? "Switcher Up/Down applies collections immediately." : "Switcher Up/Down only selects collections.")
    }

    @objc func changeEverywhereAppsDisplayMode(_ sender: Any?) {
        let rawValue = app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup?.selectedItem?.representedObject as? String
        let mode = rawValue.flatMap(SwitcherEverywhereAppsDisplayMode.init(rawValue:)) ?? .hidden
        app.settingsService.setSwitcherEverywhereAppsDisplayMode(mode)
        app.saveSettings()
        app.switcherCoordinator.blocklistController.refreshVisibleSwitcherAfterSettingsChange()
        app.setStatus(mode.statusText)
    }

    @objc func toggleReopenRunningAppsWithoutWindows(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch?.state == .on
        app.settingsService.setSwitcherReopenRunningAppsWithoutWindows(isEnabled)
        app.saveSettings()
        app.setStatus(isEnabled ? "Running apps without visible windows will be reopened." : "Running apps without visible windows will only be activated.")
    }

    @objc func toggleAdaptiveAppSizing(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.adaptiveAppSizingSwitch?.state == .on
        app.settingsService.setSwitcherAdaptiveAppSizing(isEnabled)
        app.saveSettings()
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.renderingController.renderSwitcherItems()
        }
        app.setStatus(isEnabled ? "Adaptive app sizing enabled." : "Adaptive app sizing disabled.")
    }

    @objc func toggleQuickAccessDuplicateConnections(_ sender: Any?) {
        let isEnabled = app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch?.state == .on
        app.settingsService.setSwitcherConnectQuickAccessDuplicates(isEnabled)
        app.saveSettings()
        if app.switcherCoordinator.renderer.panel?.isVisible == true {
            app.switcherCoordinator.renderingController.renderSwitcherItems()
        }
        app.setStatus(isEnabled ? "Quick Access connections enabled." : "Quick Access connections disabled.")
    }

    func refreshAutoHighlightControl() {
        guard app.settingsUI.appSwitcher.autoHighlightSwitch != nil else {
            return
        }
        app.settingsUI.appSwitcher.autoHighlightSwitch.state = isAutoHighlightEnabled ? .on : .off
    }

    func refreshCollectionBrowsingControl() {
        guard app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch != nil else {
            return
        }
        app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch.state = shouldApplyCollectionWhileBrowsing ? .on : .off
    }

    func refreshViewerSharedAppsControl() {
        guard app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup != nil else {
            return
        }
        let mode = currentEverywhereAppsDisplayMode
        app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup.selectItem(withTitle: mode.title)
    }

    func refreshReopenWithoutWindowsControl() {
        guard app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch != nil else {
            return
        }
        app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch.state =
            shouldReopenRunningAppsWithoutWindows ? .on : .off
    }

    func refreshQuickAccessDuplicateConnectionsControl() {
        guard app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch != nil else {
            return
        }
        app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch.state =
            shouldConnectQuickAccessDuplicates ? .on : .off
    }

    @objc func refreshBlocklistOptions(_ sender: Any?) {
        app.switcherCoordinator.appIdentityCacheController.clearSwitcherAppIdentityCaches()
        app.switcherCoordinator.assignmentControlsController.refreshAppSwitcherControls(forceDiscovery: true)
        app.setStatus("Switcher app list refreshed.")
    }

    @objc func refreshAssignmentOptions(_ sender: Any?) {
        app.switcherCoordinator.appIdentityCacheController.clearSwitcherAppIdentityCaches()
        app.switcherCoordinator.assignmentControlsController.refreshAppSwitcherControls(forceDiscovery: true)
        app.setStatus("Switcher assignment app list refreshed.")
    }
}
