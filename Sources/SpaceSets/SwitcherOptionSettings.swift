import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

extension AppDelegate {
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
    let isEnabled = switcherAutoHighlightCheckbox?.state == .on
    settings.switcherAutoHighlight = isEnabled
    saveSettings()
    if !isEnabled {
        switcherPreviewedApplication = nil
    }
    setStatus(isEnabled ? "Auto highlight enabled." : "Auto highlight disabled.")
}

@objc func toggleSwitcherApplyCollectionWhileBrowsing(_ sender: Any?) {
    let isEnabled = switcherApplyCollectionWhileBrowsingCheckbox?.state == .on
    settings.switcherApplyCollectionWhileBrowsing = isEnabled
    saveSettings()
    setStatus(isEnabled ? "Switcher Up/Down applies collections immediately." : "Switcher Up/Down only selects collections.")
}

@objc func changeSwitcherEverywhereAppsDisplayMode(_ sender: Any?) {
    let rawValue = switcherEverywhereAppsDisplayModePopup?.selectedItem?.representedObject as? String
    let mode = rawValue.flatMap(SwitcherEverywhereAppsDisplayMode.init(rawValue:)) ?? .hidden
    settings.switcherEverywhereAppsDisplayMode = mode
    settings.switcherHideEveryCollectionAppsInViewer = mode == .hidden
    saveSettings()
    refreshVisibleSwitcherAfterAssignmentChange()
    setStatus(mode.statusText)
}

@objc func toggleSwitcherReopenRunningAppsWithoutWindows(_ sender: Any?) {
    let isEnabled = switcherReopenRunningAppsWithoutWindowsCheckbox?.state == .on
    settings.switcherReopenRunningAppsWithoutWindows = isEnabled
    saveSettings()
    setStatus(isEnabled ? "Running apps without visible windows will be reopened." : "Running apps without visible windows will only be activated.")
}

func refreshSwitcherAutoHighlightControl() {
    guard switcherAutoHighlightCheckbox != nil else {
        return
    }
    switcherAutoHighlightCheckbox.state = isSwitcherAutoHighlightEnabled ? .on : .off
}

func refreshSwitcherCollectionBrowsingControl() {
    guard switcherApplyCollectionWhileBrowsingCheckbox != nil else {
        return
    }
    switcherApplyCollectionWhileBrowsingCheckbox.state = shouldApplySwitcherCollectionWhileBrowsing ? .on : .off
}

func refreshSwitcherViewerSharedAppsControl() {
    guard switcherEverywhereAppsDisplayModePopup != nil else {
        return
    }
    let mode = currentSwitcherEverywhereAppsDisplayMode
    switcherEverywhereAppsDisplayModePopup.selectItem(withTitle: mode.title)
}

func refreshSwitcherReopenWithoutWindowsControl() {
    guard switcherReopenRunningAppsWithoutWindowsCheckbox != nil else {
        return
    }
    switcherReopenRunningAppsWithoutWindowsCheckbox.state = shouldReopenRunningAppsWithoutWindows ? .on : .off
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
