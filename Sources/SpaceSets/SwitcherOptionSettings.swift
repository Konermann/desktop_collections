import AppKit
import Foundation

extension AppCoordinator {
var isSwitcherAutoHighlightEnabled: Bool {
    settings.switcherAutoHighlight ?? false
}

var shouldApplySwitcherCollectionWhileBrowsing: Bool {
    settings.switcherApplyCollectionWhileBrowsing ?? false
}

var currentSwitcherEverywhereAppsDisplayMode: SwitcherEverywhereAppsDisplayMode {
    if let mode = settings.switcherEverywhereAppsDisplayMode {
        return mode
    }

    return (settings.switcherHideEveryCollectionAppsInViewer ?? true) ?
        .hidden :
        .mergedIntoCollections
}

var shouldReopenRunningAppsWithoutWindows: Bool {
    settings.switcherReopenRunningAppsWithoutWindows ?? true
}

@objc func toggleSwitcherAutoHighlight(_ sender: Any?) {
    let isEnabled = settingsUI.appSwitcher.autoHighlightSwitch?.state == .on
    settingsService.setSwitcherAutoHighlight(isEnabled)
    saveSettings()
    if !isEnabled {
        switcherPreviewedApplication = nil
    }
    setStatus(isEnabled ? "Auto highlight enabled." : "Auto highlight disabled.")
}

@objc func toggleSwitcherApplyCollectionWhileBrowsing(_ sender: Any?) {
    let isEnabled = settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch?.state == .on
    settingsService.setSwitcherApplyCollectionWhileBrowsing(isEnabled)
    saveSettings()
    setStatus(isEnabled ? "Switcher Up/Down applies collections immediately." : "Switcher Up/Down only selects collections.")
}

@objc func changeSwitcherEverywhereAppsDisplayMode(_ sender: Any?) {
    let rawValue = settingsUI.appSwitcher.everywhereAppsDisplayModePopup?.selectedItem?.representedObject as? String
    let mode = rawValue.flatMap(SwitcherEverywhereAppsDisplayMode.init(rawValue:)) ?? .hidden
    settingsService.setSwitcherEverywhereAppsDisplayMode(mode)
    saveSettings()
    refreshVisibleSwitcherAfterAssignmentChange()
    setStatus(mode.statusText)
}

@objc func toggleSwitcherReopenRunningAppsWithoutWindows(_ sender: Any?) {
    let isEnabled = settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch?.state == .on
    settingsService.setSwitcherReopenRunningAppsWithoutWindows(isEnabled)
    saveSettings()
    setStatus(isEnabled ? "Running apps without visible windows will be reopened." : "Running apps without visible windows will only be activated.")
}

func refreshSwitcherAutoHighlightControl() {
    guard settingsUI.appSwitcher.autoHighlightSwitch != nil else {
        return
    }
    settingsUI.appSwitcher.autoHighlightSwitch.state = isSwitcherAutoHighlightEnabled ? .on : .off
}

func refreshSwitcherCollectionBrowsingControl() {
    guard settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch != nil else {
        return
    }
    settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch.state = shouldApplySwitcherCollectionWhileBrowsing ? .on : .off
}

func refreshSwitcherViewerSharedAppsControl() {
    guard settingsUI.appSwitcher.everywhereAppsDisplayModePopup != nil else {
        return
    }
    let mode = currentSwitcherEverywhereAppsDisplayMode
    settingsUI.appSwitcher.everywhereAppsDisplayModePopup.selectItem(withTitle: mode.title)
}

func refreshSwitcherReopenWithoutWindowsControl() {
    guard settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch != nil else {
        return
    }
    settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch.state = shouldReopenRunningAppsWithoutWindows ? .on : .off
}

@objc func refreshSwitcherBlocklistOptions(_ sender: Any?) {
    clearSwitcherAppIdentityCaches()
    refreshSwitcherBlocklistControls()
    setStatus("Switcher app list refreshed.")
}

@objc func refreshSwitcherAssignmentOptions(_ sender: Any?) {
    clearSwitcherAppIdentityCaches()
    refreshSwitcherAssignmentControls()
    setStatus("Switcher assignment app list refreshed.")
}
}
