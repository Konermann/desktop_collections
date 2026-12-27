import AppKit
import ServiceManagement

/// Login item, restart, reset and the log. The page "General" shows most of it.
final class SystemController: NSObject, NSMenuDelegate, ObservableObject {
    private unowned let app: AppCoordinator
    @Published private(set) var loginItemStatus = SMAppService.Status.notRegistered
    @Published private(set) var managesDesktops = false
    private(set) lazy var startAtLoginMenuItem = app.menuItem(
        "Start at Login",
        target: self,
        action: #selector(toggleStartAtLogin(_:))
    )

    init(app: AppCoordinator) {
        self.app = app
    }

    func refreshSettings() {
        refreshStartAtLogin()
        managesDesktops = app.settings.automaticallyManageSpacesForCollections == true
    }

    /// What a problem report needs to know about this Mac.
    func logStart() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let startAtLogin = switch SMAppService.mainApp.status {
        case .enabled: "on"
        case .requiresApproval: "needs approval"
        default: "off"
        }
        desktopCollectionsDebugLog(
            "started version=\(version ?? "unknown") macOS=\(ProcessInfo.processInfo.operatingSystemVersionString) " +
                "accessibility=\(AXIsProcessTrusted()) startAtLogin=\(startAtLogin)",
            category: "Lifecycle"
        )
    }

    // MARK: Files

    @objc func copyLog() {
        let log = DesktopCollectionsDebugLog.shared.read()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(log, forType: .string)
        app.setStatus(log.isEmpty ? "The log is empty." : "Copied the log.")
    }

    @objc func showLogInFinder() {
        let url = DesktopCollectionsDebugLog.shared.url
        // Finder can only show a file that exists.
        desktopCollectionsDebugLog("showing the log in Finder", category: "Diagnostics")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func clearLog() {
        DesktopCollectionsDebugLog.shared.clear()
        app.setStatus("Cleared the log.")
    }

    func showSettingsFileInFinder() {
        _ = app.settingsService.save()
        NSWorkspace.shared.activateFileViewerSelecting([app.settingsService.settingsURL])
    }

    // MARK: Desktops

    func openKeyboardSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"),
              NSWorkspace.shared.open(url) else {
            app.setStatus("Could not open the Keyboard settings.", isError: true)
            return
        }
        app.setStatus("Choose Keyboard Shortcuts, then Mission Control.")
    }

    func setManagesDesktops(_ isOn: Bool) {
        app.settingsService.setAutomaticSpaceManagementEnabled(isOn)
        app.saveSettings()
        refreshSettings()
        app.logChange("Add and remove desktops automatically: \(isOn ? "on" : "off").")
    }

    // MARK: Login

    func setStartAtLoginEnabled(_ enabled: Bool, reportsStatus: Bool = true) {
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
                    app.logChange("Start at login: \(enabled ? "on" : "off").")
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

        refreshStartAtLogin()
    }

    @objc func toggleStartAtLogin(_ sender: Any?) {
        setStartAtLoginEnabled(![.enabled, .requiresApproval].contains(SMAppService.mainApp.status))
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refreshStartAtLogin()
    }

    private func refreshStartAtLogin() {
        loginItemStatus = SMAppService.mainApp.status
        startAtLoginMenuItem.title = switch loginItemStatus {
        case .enabled: "Disable Start at Login"
        case .requiresApproval: "Start at Login Requires Approval"
        default: "Enable Start at Login"
        }
    }

    // MARK: Restart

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

    // MARK: Reset

    func askToResetSettings() {
        confirmReset(
            title: "Reset Settings?",
            message: "Sets shortcuts and options back. Your collections, apps, names and browsers stay.",
            buttonTitle: "Reset Settings",
            factoryReset: false
        )
    }

    func askForFactoryReset() {
        confirmReset(
            title: "Factory Reset Desktop Collections?",
            message: "Deletes all collections, settings, statistics and the log, then shows the welcome window again. The login item and the default browser stay as they are.",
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
            app.settingsService.factoryReset(displays: app.displays, desktops: app.desktopSpaceIDByDisplayID)
            app.switcherCoordinator.usageController.clearStatistics()
            app.switcherCoordinator.appUsageOrder.removeAll()
            DesktopCollectionsDebugLog.shared.clear()
        } else {
            app.settingsService.resetPreferences()
        }
        app.appSettingsController.forgetUndo()
        app.saveSettings()
        app.spacesAPI.missionControlWaitTime = app.settings.spacesMissionControlWaitTime ?? 0.3
        app.hotKeyCoordinator.unregisterHotKeys()
        app.hotKeyCoordinator.registerHotKeys()
        app.invalidateSwitcherPlacementStatusCache()
        app.refreshDesktopSpaceCache()
        app.updateController.applySetting()
        app.settingsWindowCoordinator.refreshSelectedPage()
        app.setStatus(factoryReset ? "Everything is as it was in the beginning." : "Shortcuts and options are as they were in the beginning.")
        if factoryReset {
            app.onboardingCoordinator.show()
        }
    }
}
