import AppKit
import Foundation
import ServiceManagement

final class SystemController: NSObject, NSMenuDelegate {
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

    @objc func openMissionControlShortcutSettings(_ sender: Any?) {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
        ), NSWorkspace.shared.open(url) else {
            app.setStatus("Could not open Keyboard settings.", isError: true)
            return
        }
        app.setStatus("Opened Keyboard settings. Choose Keyboard Shortcuts, then Mission Control.")
    }

    func setStartAtLoginEnabled(_ enabled: Bool, reportsStatus: Bool = true) {
        guard #available(macOS 13.0, *) else {
            return
        }

        do {
            if enabled {
                switch SMAppService.mainApp.status {
                case .enabled, .requiresApproval:
                    break
                default:
                    try SMAppService.mainApp.register()
                }
            } else {
                switch SMAppService.mainApp.status {
                case .enabled, .requiresApproval:
                    try SMAppService.mainApp.unregister()
                default:
                    break
                }
            }

            if reportsStatus {
                if enabled, SMAppService.mainApp.status == .requiresApproval {
                    app.setStatus(
                        "Approve Desktop Collections in System Settings > General > Login Items.",
                        isError: true
                    )
                } else {
                    app.setStatus(enabled
                        ? "Added Desktop Collections to Login Items."
                        : "Removed Desktop Collections from Login Items.")
                }
            }
        } catch {
            if reportsStatus {
                app.setStatus(
                    "Could not update Login Items: \(error.localizedDescription)",
                    isError: true
                )
            } else {
                desktopCollectionsDebugLog("could not update Login Items error=\(error.localizedDescription)", category: "System")
            }
        }

        refreshStartAtLoginMenuItem()
    }

    @objc func toggleStartAtLogin(_ sender: Any?) {
        guard #available(macOS 13.0, *) else {
            app.setStatus("Start at Login requires macOS 13 or newer.", isError: true)
            return
        }

        let shouldEnable: Bool
        if let control = sender as? NSButton {
            shouldEnable = control.state == .on
        } else {
            switch SMAppService.mainApp.status {
            case .enabled, .requiresApproval:
                shouldEnable = false
            default:
                shouldEnable = true
            }
        }
        setStartAtLoginEnabled(shouldEnable)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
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
        restart()
    }

    func restart(arguments: [String] = []) {
        let bundleURL = Bundle.main.bundleURL.standardizedFileURL
        guard FileManager.default.fileExists(atPath: bundleURL.path) else {
            app.setStatus(
                "Could not restart Desktop Collections because the application bundle is no longer at \(bundleURL.path).",
                isError: true
            )
            return
        }

        _ = app.flushSettings()
        app.switcherCoordinator.usageController.flush()
        desktopCollectionsDebugLog(
            "restarting Desktop Collections from \(bundleURL.path)",
            category: "Lifecycle"
        )

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            """
            trap '' HUP
            pid="$1"
            bundle="$2"
            attempts=0
            while kill -0 "$pid" 2>/dev/null && [ "$attempts" -lt 100 ]; do
                sleep 0.05
                attempts=$((attempts + 1))
            done
            shift 2
            exec /usr/bin/open -n -g "$bundle" --args "$@"
            """,
            "desktop-collections-restart",
            String(ProcessInfo.processInfo.processIdentifier),
            bundleURL.path
        ] + arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            NSApp.terminate(nil)
        } catch {
            app.setStatus("Could not restart Desktop Collections: \(error.localizedDescription)", isError: true)
        }
    }

    @objc func revealSettingsFile(_ sender: Any?) {
        _ = app.settingsService.save()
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
            message: "Remove all collections, configured apps, names, browser assignments, usage statistics, and logs, then show the welcome window again. The Login Item and the default browser are not changed.",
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
            DesktopCollectionsDebugLog.shared.clear()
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
        app.updateController.applySetting()
        app.settingsWindowCoordinator.refreshSelectedSettingsTabControls()
        app.settingsWindowCoordinator.scheduleSettingsTabLayout()
        app.setStatus(factoryReset ? "Desktop Collections was restored to factory defaults." : "Settings restored to defaults.")
        if factoryReset {
            app.onboardingCoordinator.show()
        }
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
            title: "Updates",
            description: "Desktop Collections contacts GitHub only if this is on or if you choose Check Now.",
            to: stack,
            content: app.updateController.addSettings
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

        let shortcutGuide = copyableLabel(
            "Required once: in Keyboard Shortcuts > Mission Control, enable every Switch to Desktop entry used by your collections. Use Control+1 through Control+0 for Desktops 1-10 and add Option for Desktops 11-20."
        )
        shortcutGuide.font = .systemFont(ofSize: 12)
        shortcutGuide.textColor = .secondaryLabelColor
        shortcutGuide.maximumNumberOfLines = 4
        shortcutGuide.lineBreakMode = .byWordWrapping
        stack.addArrangedSubview(shortcutGuide)
        stack.addArrangedSubview(settingsButton(
            title: "Open Keyboard Settings",
            symbol: "keyboard",
            action: #selector(openMissionControlShortcutSettings(_:)),
            toolTip: "Open macOS Keyboard settings. Then choose Keyboard Shortcuts > Mission Control."
        ))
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
        app.switcherCoordinator.optionsController.addGeneralSettings(to: stack)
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
            toolTip: "Remove all settings, usage statistics, and logs."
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
