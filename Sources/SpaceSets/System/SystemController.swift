import AppKit
import Foundation
import ServiceManagement

final class SystemController: NSObject {
    private unowned let app: AppCoordinator

    init(app: AppCoordinator) {
        self.app = app
    }

    @objc func copyDebugLog(_ sender: Any?) {
        let log = SpaceSetsDebugLog.shared.read()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(log, forType: .string)
        app.setStatus(log.isEmpty ? "Debug log is empty." : "Copied debug log.")
    }

    @objc func revealDebugLog(_ sender: Any?) {
        let url = SpaceSetsDebugLog.shared.url
        SpaceSetsDebugLog.shared.append("revealing debug log at \(url.path)", category: "Diagnostics")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func clearDebugLog(_ sender: Any?) {
        SpaceSetsDebugLog.shared.clear()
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
            app.setStatus("Approve SpaceSets in System Settings > General > Login Items.", isError: true)
        default:
            do {
                try SMAppService.mainApp.register()
            } catch {
                app.setStatus("Could not add SpaceSets to Login Items: \(error.localizedDescription)", isError: true)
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
                app.setStatus("Removed SpaceSets from Login Items.")
            } else {
                try SMAppService.mainApp.register()
                app.setStatus("Added SpaceSets to Login Items.")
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
            app.settingsUI.startAtLoginCheckbox?.toolTip = "Remove SpaceSets from macOS Login Items."
        case .requiresApproval:
            app.settingsUI.startAtLoginMenuItem?.title = "Start at Login Requires Approval"
            app.settingsUI.startAtLoginCheckbox?.state = .off
            app.settingsUI.startAtLoginCheckbox?.toolTip =
                "Approve SpaceSets in System Settings > General > Login Items."
        default:
            app.settingsUI.startAtLoginMenuItem?.title = "Enable Start at Login"
            app.settingsUI.startAtLoginCheckbox?.state = .off
            app.settingsUI.startAtLoginCheckbox?.toolTip = "Add SpaceSets to macOS Login Items."
        }
    }

    @objc func toggleAutomaticSpaceManagement(_ sender: NSSwitch) {
        app.settingsService.setAutomaticSpaceManagementEnabled(sender.state == .on)
        app.saveSettings()
        app.setStatus(sender.state == .on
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

    @objc func restartSpaceSets(_ sender: Any?) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", Bundle.main.bundleURL.path]

        do {
            try process.run()
            NSApp.terminate(nil)
        } catch {
            app.setStatus("Could not restart SpaceSets: \(error.localizedDescription)", isError: true)
        }
    }

    @objc func revealSettingsFile(_ sender: Any?) {
        app.saveSettings()
        NSWorkspace.shared.activateFileViewerSelecting([app.settingsService.settingsURL])
        app.setStatus("Revealed settings.json in Finder.")
    }

    func makeSettingsTab() -> NSView {
        let stack = makeTabStack()
        stack.addArrangedSubview(sectionTitle("Settings"))

        app.settingsUI.startAtLoginCheckbox = settingsSwitch(
            target: self,
            action: #selector(toggleStartAtLogin(_:))
        )
        stack.addArrangedSubview(switchRow(
            "Start SpaceSets at Login",
            switchControl: app.settingsUI.startAtLoginCheckbox,
            toolTip: "Add or remove SpaceSets from macOS Login Items."
        ))

        stack.addArrangedSubview(sectionTitle("Desktop Collections"))
        app.settingsUI.automaticSpaceManagementSwitch = settingsSwitch(
            target: self,
            action: #selector(toggleAutomaticSpaceManagement(_:))
        )
        refreshAutomaticSpaceManagementSwitch()
        stack.addArrangedSubview(switchRow(
            "Keep Native Spaces Matched to Collections (Experimental)",
            switchControl: app.settingsUI.automaticSpaceManagementSwitch,
            toolTip: "Off by default. When collections are added or deleted, use Mission Control Accessibility controls to make every monitor's normal Space count match the collection count. Fullscreen Spaces are ignored."
        ))

        app.settingsUI.appSwitcher.autoHighlightSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleAutoHighlight(_:))
        )
        app.settingsUI.appSwitcher.autoHighlightSwitch.state =
            app.switcherCoordinator.optionsController.isAutoHighlightEnabled ? .on : .off
        stack.addArrangedSubview(switchRow(
            "Auto Highlight Selected App",
            switchControl: app.settingsUI.appSwitcher.autoHighlightSwitch,
            toolTip: "When enabled, moving through the tab switcher previews the selected app in the background. Off by default."
        ))

        app.settingsUI.appSwitcher.adaptiveAppSizingSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleAdaptiveAppSizing(_:))
        )
        app.settingsUI.appSwitcher.adaptiveAppSizingSwitch.state =
            app.switcherCoordinator.optionsController.isAdaptiveSizingEnabled ? .on : .off
        stack.addArrangedSubview(switchRow(
            "Adapt App Icon Size to Usage",
            switchControl: app.settingsUI.appSwitcher.adaptiveAppSizingSwitch,
            toolTip: "On by default. Frequently used app icons grow and less-used icons shrink within a fixed 0.70x to 1.30x range."
        ))

        app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleQuickAccessDuplicateConnections(_:))
        )
        app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch.state =
            app.switcherCoordinator.optionsController.shouldConnectQuickAccessDuplicates ? .on : .off
        stack.addArrangedSubview(switchRow(
            "Connect Quick Access Window Copies",
            switchControl: app.settingsUI.appSwitcher.connectQuickAccessDuplicatesSwitch,
            toolTip: "On by default. Draw a blue line between a Window-per-Collection app in Quick Access and its copy in the currently selected collection."
        ))

        app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleApplyCollectionWhileBrowsing(_:))
        )
        app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch.state =
            app.switcherCoordinator.optionsController.shouldApplyCollectionWhileBrowsing ? .on : .off
        stack.addArrangedSubview(switchRow(
            "Apply Collections While Browsing Switcher",
            switchControl: app.settingsUI.appSwitcher.applyCollectionWhileBrowsingSwitch,
            toolTip: "When enabled, Up and Down in the tab switcher immediately switch desktops. Off by default; otherwise Up and Down only choose a collection until you activate an app."
        ))

        let everywhereRow = horizontalRow()
        let everywhereLabel = copyableLabel("Quick Access Apps")
        everywhereLabel.widthAnchor.constraint(equalToConstant: 150).isActive = true
        app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup = NSPopUpButton(frame: .zero, pullsDown: false)
        app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup.widthAnchor.constraint(equalToConstant: 230).isActive = true
        for mode in SwitcherEverywhereAppsDisplayMode.allCases {
            app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup.addItem(withTitle: mode.title)
            app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup.lastItem?.representedObject = mode.rawValue
        }
        app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup.target = app.switcherCoordinator.optionsController
        app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup.action =
            #selector(SwitcherOptionsController.changeEverywhereAppsDisplayMode(_:))
        app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup.selectItem(
            withTitle: app.switcherCoordinator.optionsController.currentEverywhereAppsDisplayMode.title
        )
        app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup.toolTip =
            "Choose whether quick-access apps are hidden, repeated in normal rows, or shown as a separate top row in the tab switcher."
        everywhereRow.addArrangedSubview(everywhereLabel)
        everywhereRow.addArrangedSubview(app.settingsUI.appSwitcher.everywhereAppsDisplayModePopup)
        stack.addArrangedSubview(everywhereRow)

        app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch = settingsSwitch(
            target: app.switcherCoordinator.optionsController,
            action: #selector(SwitcherOptionsController.toggleReopenRunningAppsWithoutWindows(_:))
        )
        app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch.state =
            app.switcherCoordinator.optionsController.shouldReopenRunningAppsWithoutWindows ? .on : .off
        stack.addArrangedSubview(switchRow(
            "Reopen Running Apps Without Visible Windows",
            switchControl: app.settingsUI.appSwitcher.reopenRunningAppsWithoutWindowsSwitch,
            toolTip: "When enabled, selecting a running app with no visible normal window sends an open/reopen request instead of only activating it. On by default."
        ))

        let restartButton = NSButton(
            title: "Restart SpaceSets",
            target: self,
            action: #selector(restartSpaceSets(_:))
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
            target: self,
            action: #selector(copyDebugLog(_:))
        )
        copyLogButton.bezelStyle = .rounded
        copyLogButton.toolTip = "Copy SpaceSets debug.log to the clipboard."
        let revealLogButton = SpaceSetsButton(
            title: "Reveal Debug Log",
            target: self,
            action: #selector(revealDebugLog(_:))
        )
        revealLogButton.bezelStyle = .rounded
        revealLogButton.toolTip = "Open Finder at the SpaceSets debug.log file."
        let clearLogButton = SpaceSetsButton(
            title: "Clear Debug Log",
            target: self,
            action: #selector(clearDebugLog(_:))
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
