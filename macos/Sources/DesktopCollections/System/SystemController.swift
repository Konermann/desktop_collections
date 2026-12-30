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
    /// An answer from macOS that came later than a newer one must not count.
    private var loginItemRequest = 0

    init(app: AppCoordinator) {
        self.app = app
    }

    func refreshSettings() {
        managesDesktops = app.settings.automaticallyManageSpacesForCollections == true
        // Often takes longer than all the rest of a page, so the page does not wait for it.
        loginItemRequest += 1
        let request = loginItemRequest
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let status = SMAppService.mainApp.status
            DispatchQueue.main.async {
                if let self, self.loginItemRequest == request {
                    self.showLoginItem(status)
                }
            }
        }
    }

    /// What a problem report needs to know about this Mac.
    func logStart() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        refreshStartAtLogin()
        let startAtLogin = switch loginItemStatus {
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

    func askToClearLog() {
        let question = Question(
            title: "Clear the log?",
            losses: ["Everything the app has noted so far. A problem from before then leaves no trace."],
            answers: ["Clear Log"]
        )
        question.ask(on: app.window) { [weak self] _ in
            DesktopCollectionsDebugLog.shared.clear()
            self?.app.setStatus("Cleared the log.")
        }
    }

    func showSettingsFileInFinder() {
        _ = app.settingsService.save()
        NSWorkspace.shared.activateFileViewerSelecting([app.settingsService.settingsURL])
    }

    // MARK: Desktops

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
        loginItemRequest += 1
        showLoginItem(SMAppService.mainApp.status)
    }

    private func showLoginItem(_ status: SMAppService.Status) {
        if loginItemStatus != status {
            loginItemStatus = status
        }
        startAtLoginMenuItem.title = switch status {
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
        Question.resetSettings.ask(on: app.window) { [weak self] _ in
            self?.performReset(factoryReset: false)
        }
    }

    func askForFactoryReset() {
        Question.factoryReset.ask(on: app.window) { [weak self] _ in
            self?.performReset(factoryReset: true)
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
        // No step from before fits to what is there now.
        app.window?.undoManager?.removeAllActions()
        app.saveSettings()
        app.spacesAPI.missionControlWaitTime = app.settings.spacesMissionControlWaitTime ?? 0.3
        app.hotKeyCoordinator.unregisterHotKeys()
        app.hotKeyCoordinator.registerHotKeys()
        app.invalidateSwitcherPlacementStatusCache()
        app.refreshDesktopSpaceCache()
        app.updateController.applySetting()
        app.motionSettingsController.apply()
        app.settingsWindowCoordinator.refreshSelectedPage()
        app.setStatus(factoryReset ? "Everything is as it was in the beginning." : "Shortcuts and options are as they were in the beginning.")
        if factoryReset {
            app.onboardingCoordinator.show()
        }
    }
}

extension Question {
    static let resetSettings = Question(
        title: "Reset the settings?",
        losses: ["Your shortcuts", "All options for the switcher, desktops, links and updates"],
        keeps: ["Your collections, with their apps, names and browsers", "The statistics"],
        answers: ["Reset Settings"]
    )

    static let factoryReset = Question(
        title: "Start all over again?",
        losses: [
            "Your collections and their lists of apps",
            "All shortcuts and options",
            "The statistics and the log"
        ],
        keeps: ["Your apps, windows and desktops", "The login item and the default browser"],
        word: "reset",
        answers: ["Factory Reset"]
    )
}
