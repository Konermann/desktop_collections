import AppKit
import Foundation

extension AppCoordinator {
func makeSettingsTab() -> NSView {
    let stack = makeTabStack()
    stack.addArrangedSubview(sectionTitle("Settings"))

    settingsUI.startAtLoginCheckbox = settingsSwitch(
        target: systemController,
        action: #selector(SystemController.toggleStartAtLogin(_:))
    )
    stack.addArrangedSubview(switchRow(
        "Start SpaceSets at Login",
        switchControl: settingsUI.startAtLoginCheckbox,
        toolTip: "Add or remove SpaceSets from macOS Login Items."
    ))

    settingsUI.appSwitcher.autoHighlightSwitch = settingsSwitch(target: self, action: #selector(toggleSwitcherAutoHighlight(_:)))
    settingsUI.appSwitcher.autoHighlightSwitch.state = isSwitcherAutoHighlightEnabled ? .on : .off
    stack.addArrangedSubview(switchRow(
        "Auto Highlight Selected App",
        switchControl: settingsUI.appSwitcher.autoHighlightSwitch,
        toolTip: "When enabled, moving through the tab switcher previews the selected app in the background. Off by default."
    ))

    settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch = settingsSwitch(
        target: self,
        action: #selector(toggleSwitcherApplyCollectionWhileBrowsing(_:))
    )
    settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch.state = shouldApplySwitcherCollectionWhileBrowsing ? .on : .off
    stack.addArrangedSubview(switchRow(
        "Apply Collections While Browsing Switcher",
        switchControl: settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch,
        toolTip: "When enabled, Up and Down in the tab switcher immediately switch desktops. Off by default; otherwise Up and Down only choose a collection until you activate an app."
    ))

    let everywhereRow = horizontalRow()
    let everywhereLabel = copyableLabel("Everywhere Apps")
    everywhereLabel.widthAnchor.constraint(equalToConstant: 150).isActive = true
    settingsUI.appSwitcher.everywhereAppsDisplayModePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    settingsUI.appSwitcher.everywhereAppsDisplayModePopup.widthAnchor.constraint(equalToConstant: 230).isActive = true
    for mode in SwitcherEverywhereAppsDisplayMode.allCases {
        settingsUI.appSwitcher.everywhereAppsDisplayModePopup.addItem(withTitle: mode.title)
        settingsUI.appSwitcher.everywhereAppsDisplayModePopup.lastItem?.representedObject = mode.rawValue
    }
    settingsUI.appSwitcher.everywhereAppsDisplayModePopup.target = self
    settingsUI.appSwitcher.everywhereAppsDisplayModePopup.action = #selector(changeSwitcherEverywhereAppsDisplayMode(_:))
    settingsUI.appSwitcher.everywhereAppsDisplayModePopup.selectItem(withTitle: currentSwitcherEverywhereAppsDisplayMode.title)
    settingsUI.appSwitcher.everywhereAppsDisplayModePopup.toolTip = "Choose whether apps assigned to Every Collection are hidden, repeated in normal rows, or shown as a separate top row in the tab switcher."
    everywhereRow.addArrangedSubview(everywhereLabel)
    everywhereRow.addArrangedSubview(settingsUI.appSwitcher.everywhereAppsDisplayModePopup)
    stack.addArrangedSubview(everywhereRow)

    settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch = settingsSwitch(
        target: self,
        action: #selector(toggleSwitcherReopenRunningAppsWithoutWindows(_:))
    )
    settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch.state = shouldReopenRunningAppsWithoutWindows ? .on : .off
    stack.addArrangedSubview(switchRow(
        "Reopen Running Apps Without Visible Windows",
        switchControl: settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch,
        toolTip: "When enabled, selecting a running app with no visible normal window sends an open/reopen request instead of only activating it. On by default."
    ))

    let restartButton = NSButton(
        title: "Restart SpaceSets",
        target: systemController,
        action: #selector(SystemController.restartSpaceSets(_:))
    )
    restartButton.bezelStyle = .rounded
    restartButton.toolTip = "Quit and reopen SpaceSets. Useful after local development builds."
    stack.addArrangedSubview(restartButton)

    stack.addArrangedSubview(sectionTitle("Diagnostics"))
    let logPath = copyableLabel(SpaceSetsDebugLog.shared.url.path)
    logPath.font = .systemFont(ofSize: 11)
    logPath.textColor = .secondaryLabelColor
    logPath.lineBreakMode = .byTruncatingMiddle
    logPath.maximumNumberOfLines = 2
    stack.addArrangedSubview(logPath)

    let diagnosticsRow = horizontalRow()
    let copyLogButton = SpaceSetsButton(
        title: "Copy Debug Log",
        target: systemController,
        action: #selector(SystemController.copyDebugLog(_:))
    )
    copyLogButton.bezelStyle = .rounded
    copyLogButton.toolTip = "Copy SpaceSets debug.log to the clipboard."
    let revealLogButton = SpaceSetsButton(
        title: "Reveal Debug Log",
        target: systemController,
        action: #selector(SystemController.revealDebugLog(_:))
    )
    revealLogButton.bezelStyle = .rounded
    revealLogButton.toolTip = "Open Finder at the SpaceSets debug.log file."
    let clearLogButton = SpaceSetsButton(
        title: "Clear Debug Log",
        target: systemController,
        action: #selector(SystemController.clearDebugLog(_:))
    )
    clearLogButton.bezelStyle = .rounded
    clearLogButton.toolTip = "Clear the SpaceSets debug.log file."
    diagnosticsRow.addArrangedSubview(copyLogButton)
    diagnosticsRow.addArrangedSubview(revealLogButton)
    diagnosticsRow.addArrangedSubview(clearLogButton)
    stack.addArrangedSubview(diagnosticsRow)

    return makeTabContainer(stack)
}
}
