import AppKit
import Foundation
import ServiceManagement

final class SystemController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    @objc func copyDebugLog(_ sender: Any?) {
        let log = DesktopCollectionsDebugLog.shared.read()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(log, forType: .string)
        app.setStatus(log.isEmpty ? "Debug log is empty." : "Copied debug log.")
    }

    @objc func revealDebugLog(_ sender: Any?) {
        let url = DesktopCollectionsDebugLog.shared.url
        DesktopCollectionsDebugLog.shared.append("revealing debug log at \(url.path)", category: "Diagnostics")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func clearDebugLog(_ sender: Any?) {
        DesktopCollectionsDebugLog.shared.clear()
        app.setStatus("Cleared debug log.")
    }

    func ensureStartAtLoginEnabled() {
        guard #available(macOS 13.0, *) else {
            return
        }

        switch SMAppService.mainApp.status {
        case .enabled:
            break
        case .requiresApproval:
            app.setStatus("Approve Desktop Collections in System Settings > General > Login Items.", isError: true)
        default:
            do {
                try SMAppService.mainApp.register()
            } catch {
                app.setStatus("Could not add Desktop Collections to Login Items: \(error.localizedDescription)", isError: true)
            }
        }

        refreshStartAtLoginMenuItem()
    }

    @objc func toggleStartAtLogin(_ sender: Any?) {
        guard #available(macOS 13.0, *) else {
            app.setStatus("Start at Login requires macOS 13 or newer.", isError: true)
            return
        }

        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
                app.setStatus("Removed Desktop Collections from Login Items.")
            } else {
                try SMAppService.mainApp.register()
                app.setStatus("Added Desktop Collections to Login Items.")
            }
        } catch {
            app.setStatus(error.localizedDescription, isError: true)
        }

        refreshStartAtLoginMenuItem()
    }

    func refreshStartAtLoginMenuItem() {
        guard app.settingsUI.startAtLoginMenuItem != nil || app.settingsUI.startAtLoginCheckbox != nil else {
            return
        }

        guard #available(macOS 13.0, *) else {
            app.settingsUI.startAtLoginMenuItem?.title = "Start at Login Unavailable"
            app.settingsUI.startAtLoginMenuItem?.isEnabled = false
            app.settingsUI.startAtLoginCheckbox?.isEnabled = false
            app.settingsUI.startAtLoginCheckbox?.state = .off
            return
        }

        app.settingsUI.startAtLoginMenuItem?.isEnabled = true
        app.settingsUI.startAtLoginCheckbox?.isEnabled = true
        switch SMAppService.mainApp.status {
        case .enabled:
            app.settingsUI.startAtLoginMenuItem?.title = "Disable Start at Login"
            app.settingsUI.startAtLoginCheckbox?.state = .on
            app.settingsUI.startAtLoginCheckbox?.toolTip = "Remove Desktop Collections from macOS Login Items."
        case .requiresApproval:
            app.settingsUI.startAtLoginMenuItem?.title = "Start at Login Requires Approval"
            app.settingsUI.startAtLoginCheckbox?.state = .off
            app.settingsUI.startAtLoginCheckbox?.toolTip =
                "Approve Desktop Collections in System Settings > General > Login Items."
        default:
            app.settingsUI.startAtLoginMenuItem?.title = "Enable Start at Login"
            app.settingsUI.startAtLoginCheckbox?.state = .off
            app.settingsUI.startAtLoginCheckbox?.toolTip = "Add Desktop Collections to macOS Login Items."
        }
    }

    @objc func toggleAutomaticSpaceManagement(_ sender: NSSwitch) {
        let isAutomatic = sender.state == .on
        app.settingsService.setAutomaticSpaceManagementEnabled(isAutomatic)
        app.saveSettings()
        app.setStatus(isAutomatic
            ? "Automatic native Space management enabled."
            : "Automatic native Space management disabled.")
    }

    func refreshAutomaticSpaceManagementSwitch() {
        guard app.settingsUI.automaticSpaceManagementSwitch != nil else {
            return
        }
        app.settingsUI.automaticSpaceManagementSwitch.state =
            app.settings.automaticallyManageSpacesForCollections == true ? .on : .off
    }

    @objc func restartDesktopCollections(_ sender: Any?) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", Bundle.main.bundleURL.path]

        do {
            try process.run()
            NSApp.terminate(nil)
        } catch {
            app.setStatus("Could not restart Desktop Collections: \(error.localizedDescription)", isError: true)
        }
    }

    @objc func revealSettingsFile(_ sender: Any?) {
        app.saveSettings()
        NSWorkspace.shared.activateFileViewerSelecting([app.settingsService.settingsURL])
        app.setStatus("Revealed settings.json in Finder.")
    }

    @objc func confirmResetSettings(_ sender: Any?) {
        confirmReset(
            title: "Reset Settings?",
            message: "Restore shortcuts and behavior preferences to their defaults. Collections, configured apps, names, and browser assignments are preserved.",
            buttonTitle: "Reset Settings",
            factoryReset: false
        )
    }

    @objc func confirmFactoryReset(_ sender: Any?) {
        confirmReset(
            title: "Factory Reset Desktop Collections?",
            message: "Remove all Desktop Collections collections, configured apps, names, browser assignments, and usage statistics. Login Item and macOS default-browser registrations are not changed.",
            buttonTitle: "Factory Reset",
            factoryReset: true
        )
    }

    private func confirmReset(
        title: String,
        message: String,
        buttonTitle: String,
        factoryReset: Bool
    ) {
        guard let window = app.window else {
            return
        }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: buttonTitle)
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn,
                  let self else {
                return
            }
            self.performReset(factoryReset: factoryReset)
        }
    }

    private func performReset(factoryReset: Bool) {
        app.switcherCoordinator.activationController.hideWindowSwitcher(restoreFocus: true)
        if factoryReset {
            app.settingsService.factoryReset(displays: app.spaceService.nativeSpaceOrderedDisplays())
            app.switcherCoordinator.usageController.clearStatistics()
            app.switcherCoordinator.appUsageOrder.removeAll()
        } else {
            app.settingsService.resetPreferences()
        }
        app.saveSettings()
        app.spacesAPI.missionControlWaitTime = app.settings.spacesMissionControlWaitTime ?? 0.3
        app.hotKeyCoordinator.unregisterHotKeys()
        app.hotKeyCoordinator.registerHotKeys()
        app.invalidateSwitcherPlacementStatusCache()
        app.refreshDesktopSpaceCache()
        app.collectionsController.refreshAll()
        app.switcherCoordinator.assignmentControlsController.refreshAppSwitcherControls()
        app.linkRoutingSettingsController.refreshControls()
        app.usageStatisticsController.refreshControls()
        app.settingsWindowCoordinator.refreshSelectedSettingsTabControls()
        app.settingsWindowCoordinator.scheduleSettingsTabLayout()
        app.setStatus(factoryReset ? "Desktop Collections was restored to factory defaults." : "Settings restored to defaults.")
    }

    func makeSettingsTab() -> NSView {
        let stack = makeTabStack()
        stack.addArrangedSubview(sectionTitle("General"))
        addSettingsGroup(
            title: "System",
            description: "Controls how Desktop Collections participates in your macOS session.",
            to: stack,
            content: addSystemSettings
        )
        addSettingsGroup(
            title: "Desktop Collections",
            description: "Desktop Collections keeps the number of normal Spaces on every display aligned with your collection count by default.",
            to: stack,
            content: addDesktopSettings
        )
        addSettingsGroup(
            title: "App Switcher",
            description: "Option+Tab behavior. Enabled switches represent the default Desktop Collections behavior.",
            to: stack,
            content: addAppSwitcherSettings
        )
        addSettingsGroup(
            title: "Maintenance",
            description: "Restart Desktop Collections or restore part or all of its local configuration.",
            to: stack,
            content: addMaintenanceSettings
        )
        addSettingsGroup(
            title: "Diagnostics",
            description: "Inspect or clear the local development log.",
            to: stack,
            content: addDiagnosticsSettings
        )
        return makeTabContainer(stack)
    }

    private func addSystemSettings(to stack: NSStackView) {
        app.settingsUI.startAtLoginCheckbox = settingsSwitch(target: self, action: #selector(toggleStartAtLogin(_:)))
        stack.addArrangedSubview(switchRow(
            "Start Desktop Collections at Login",
            switchControl: app.settingsUI.startAtLoginCheckbox,
            toolTip: "On by default. Add or remove Desktop Collections from macOS Login Items."
        ))
        refreshStartAtLoginMenuItem()
    }

    private func addDesktopSettings(to stack: NSStackView) {
        app.settingsUI.automaticSpaceManagementSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleAutomaticSpaceManagement(_:))
        )
        refreshAutomaticSpaceManagementSwitch()
        stack.addArrangedSubview(switchRow(
            "Automatically Manage Native Spaces",
            switchControl: app.settingsUI.automaticSpaceManagementSwitch,
            toolTip: "On by default. Keep each display's normal Space count matched to the collection count. Fullscreen Spaces are ignored."
        ))
    }

    private func addAppSwitcherSettings(to stack: NSStackView) {
        addSearchScopeSetting(to: stack)
        addAutoHighlightSetting(to: stack)
        addFitIconSizesSetting(to: stack)
        addAdaptiveSizingSetting(to: stack)
        addQuickAccessConnectionSetting(to: stack)
        addCollectionBrowsingSetting(to: stack)
        addQuickAccessModeSetting(to: stack)
        addReopenSetting(to: stack)
    }

    private func addSearchScopeSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.searchAllCollectionsSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleSearchAllCollections(_:))
        )
        app.settingsUI.appSwitcher.searchAllCollectionsSwitch.state =
            app.switcherCoordinator.optionsController.shouldSearchAllCollections ? .on : .off
        stack.addArrangedSubview(switchRow(
            "Search All Collections",
            switchControl: app.settingsUI.appSwitcher.searchAllCollectionsSwitch,
            toolTip: "On by default. Search every collection while typing in Option+Tab. Current-collection and Quick Access matches remain preferred."
        ))
    }

    private func addAutoHighlightSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.autoHighlightSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleAutoHighlight(_:))
        )
        app.settingsUI.appSwitcher.autoHighlightSwitch.state =
            app.switcherCoordinator.optionsController.isAutoHighlightEnabled ? .off : .on
        stack.addArrangedSubview(switchRow(
            "Highlight Apps Only After Selection",
            switchControl: app.settingsUI.appSwitcher.autoHighlightSwitch,
            toolTip: "On by default. Turn this off to preview apps automatically while moving through Option+Tab."
        ))
    }

    private func addAdaptiveSizingSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.adaptiveAppSizingSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleAdaptiveAppSizing(_:))
        )
        app.settingsUI.appSwitcher.adaptiveAppSizingSwitch.state =
            app.switcherCoordinator.optionsController.isAdaptiveSizingEnabled ? .on : .off
        stack.addArrangedSubview(switchRow(
            "Adapt App Icon Size to Usage",
            switchControl: app.settingsUI.appSwitcher.adaptiveAppSizingSwitch,
            toolTip: "On by default. Frequently used app icons grow and less-used icons shrink from 0.70x to 1.30x."
        ))
    }

    private func addFitIconSizesSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.fitIconSizesToAvailableSpaceSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleFitIconSizesToAvailableSpace(_:))
        )
        app.switcherCoordinator.optionsController.refreshFitIconSizesToAvailableSpaceControl()
        stack.addArrangedSubview(switchRow(
            "Resize Icons to Fit Available Space",
            switchControl: app.settingsUI.appSwitcher.fitIconSizesToAvailableSpaceSwitch,
            toolTip: "On by default. Grow the selected collection's icons when space is available, while preserving the number of icons that fit on each row."
        ))
    }

    private func addQuickAccessConnectionSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleQuickAccessDuplicateConnections(_:))
        )
        app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch.state =
            app.switcherCoordinator.optionsController.shouldConnectQuickAccessDuplicates ? .on : .off
        stack.addArrangedSubview(switchRow(
            "Connect Quick Access Window Copies",
            switchControl: app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch,
            toolTip: "On by default. Draw a blue line between matching Quick Access and current-collection windows."
        ))
    }

    private func addCollectionBrowsingSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleApplyCollectionWhileBrowsing(_:))
        )
        app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch.state =
            app.switcherCoordinator.optionsController.shouldApplyCollectionWhileBrowsing ? .off : .on
        stack.addArrangedSubview(switchRow(
            "Change Collections Only After App Selection",
            switchControl: app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch,
            toolTip: "On by default. Turn this off to switch desktops immediately while browsing collections with Up and Down."
        ))
    }

    private func addQuickAccessModeSetting(to stack: NSStackView) {
        let row = horizontalRow()
        let label = copyableLabel("Quick Access Apps")
        label.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup = popup
        popup.widthAnchor.constraint(equalToConstant: 230).isActive = true
        for mode in SwitcherEverywhereAppsDisplayMode.allCases {
            popup.addItem(withTitle: mode.title)
            popup.lastItem?.representedObject = mode.rawValue
        }
        popup.target = app.switcherCoordinator.optionsController
        popup.action = #selector(SwitcherOptionsController.changeEverywhereAppsDisplayMode(_:))
        popup.selectItem(withTitle: app.switcherCoordinator.optionsController.currentEverywhereAppsDisplayMode.title)
        popup.toolTip = "Choose whether Quick Access is hidden, merged into collections, or shown as a separate row."
        row.addArrangedSubview(label)
        row.addArrangedSubview(popup)
        stack.addArrangedSubview(row)
    }

    private func addReopenSetting(to stack: NSStackView) {
        app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleReopenRunningAppsWithoutWindows(_:))
        )
        app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch.state =
            app.switcherCoordinator.optionsController.shouldReopenRunningAppsWithoutWindows ? .on : .off
        stack.addArrangedSubview(switchRow(
            "Reopen Running Apps Without Visible Windows",
            switchControl: app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch,
            toolTip: "On by default. Selecting a running app without a visible normal window sends a reopen request."
        ))
    }

    private func addMaintenanceSettings(to stack: NSStackView) {
        let row = horizontalRow()
        row.addArrangedSubview(settingsButton(
            title: "Restart Desktop Collections",
            symbol: "arrow.clockwise",
            action: #selector(restartDesktopCollections(_:)),
            toolTip: "Quit and reopen Desktop Collections."
        ))
        row.addArrangedSubview(settingsButton(
            title: "Reset Settings",
            symbol: "arrow.counterclockwise",
            action: #selector(confirmResetSettings(_:)),
            toolTip: "Restore shortcuts and behavior preferences while preserving collections and apps."
        ))
        let factoryButton = settingsButton(
            title: "Factory Reset",
            symbol: "trash",
            action: #selector(confirmFactoryReset(_:)),
            toolTip: "Remove all Desktop Collections configuration and usage statistics."
        )
        factoryButton.contentTintColor = .systemRed
        row.addArrangedSubview(factoryButton)
        stack.addArrangedSubview(row)
    }

    private func addDiagnosticsSettings(to stack: NSStackView) {
        let logPath = copyableLabel(DesktopCollectionsDebugLog.shared.url.path)
        logPath.font = .systemFont(ofSize: 11)
        logPath.textColor = .secondaryLabelColor
        logPath.lineBreakMode = .byTruncatingMiddle
        logPath.maximumNumberOfLines = 2
        stack.addArrangedSubview(logPath)

        let row = horizontalRow()
        row.addArrangedSubview(settingsButton(
            title: "Copy Debug Log",
            symbol: "doc.on.doc",
            action: #selector(copyDebugLog(_:)),
            toolTip: "Copy debug.log to the clipboard."
        ))
        row.addArrangedSubview(settingsButton(
            title: "Reveal Debug Log",
            symbol: "folder",
            action: #selector(revealDebugLog(_:)),
            toolTip: "Reveal debug.log in Finder."
        ))
        row.addArrangedSubview(settingsButton(
            title: "Clear Debug Log",
            symbol: "trash",
            action: #selector(clearDebugLog(_:)),
            toolTip: "Clear debug.log."
        ))
        stack.addArrangedSubview(row)
    }

    private func settingsButton(
        title: String,
        symbol: String,
        action: Selector,
        toolTip: String
    ) -> NSButton {
        let button = DesktopCollectionsButton(title: title, target: self, action: action)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.imagePosition = .imageLeading
        button.bezelStyle = .rounded
        button.toolTip = toolTip
        return button
    }
}
