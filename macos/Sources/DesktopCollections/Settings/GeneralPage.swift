import ServiceManagement
import SwiftUI

struct GeneralPage: View {
    @ObservedObject var system: SystemController
    @ObservedObject var updates: UpdateController

    var body: some View {
        SettingsPage {
            start
            updating
            reset
        }
    }

    private var start: some View {
        SettingsSection("Start", note: "The app has to run for its shortcuts and links to work.") {
            SettingsBox {
                SettingsSwitch(title: "Start at login", isOn: system.loginItemStatus == .enabled) {
                    system.setStartAtLoginEnabled($0)
                }
                if system.loginItemStatus == .requiresApproval {
                    SettingsDivider()
                    SettingsRow(title: "macOS waits for your approval in the login items") {
                        Button("Open Login Items", action: SMAppService.openSystemSettingsLoginItems)
                    }
                }
            }
        }
    }

    private var updating: some View {
        SettingsSection("Updates", note: "The app contacts GitHub only if this is on or if you choose Check Now.") {
            SettingsBox {
                SettingsSwitch(
                    title: "Install updates automatically",
                    isOn: updates.isAutomatic,
                    change: updates.setAutomatic
                )
                .help("Looks for a new version once a day, checks its signature, and restarts while you are away.")
                SettingsDivider()
                SettingsRow(title: updates.result) {
                    Button("Check Now", action: updates.checkNow)
                        .disabled(updates.isBusy)
                }
            }
        }
    }

    private var reset: some View {
        SettingsSection("Restart and reset") {
            SettingsBox {
                SettingsRow(title: "Quits the app and opens it again") {
                    Button("Restart App") { system.restart() }
                }
                SettingsDivider()
                SettingsRow(title: "Sets shortcuts and options back, keeps your collections and apps") {
                    Button("Reset Settings...", action: system.askToResetSettings)
                }
                SettingsDivider()
                SettingsRow(title: "Deletes collections, settings, statistics and the log") {
                    Button("Factory Reset...", role: .destructive, action: system.askForFactoryReset)
                }
            }
        }
    }
}
