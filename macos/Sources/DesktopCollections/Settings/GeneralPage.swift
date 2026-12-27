import ServiceManagement
import SwiftUI

struct GeneralPage: View {
    @ObservedObject var system: SystemController
    @ObservedObject var updates: UpdateController

    var body: some View {
        SettingsPage {
            start
            desktops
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

    private var desktops: some View {
        SettingsSection("Desktops", note: "Each collection has its own desktop on every display.") {
            SettingsBox {
                SettingsSwitch(
                    title: "Add and remove desktops automatically",
                    isOn: system.managesDesktops,
                    change: system.setManagesDesktops
                )
                .help("A new collection gets a desktop of its own, and a removed one takes it along. Other desktops stay as they are.")
                SettingsDivider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Needed once: \(DesktopKeys.instruction)")
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .bottom) {
                        DesktopKeys()
                        Spacer(minLength: 12)
                        Button("Open Keyboard Settings", action: system.openKeyboardSettings)
                    }
                }
                .padding(14)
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

/// The keys that macOS needs, because it lets no app switch desktops in another way.
struct DesktopKeys: View {
    static let instruction = "turn on \"Switch to Desktop\" for each of your desktops, under Keyboard Shortcuts > Mission Control. Use these keys:"

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
            row("Desktop 1 to 10", first: ["⌃", "1"], last: ["⌃", "0"])
            row("Desktop 11 to 20", first: ["⌃", "⌥", "1"], last: ["⌃", "⌥", "0"])
        }
        .fixedSize()
    }

    private func row(_ title: String, first: [String], last: [String]) -> some View {
        GridRow {
            Text(title)
            HStack(spacing: 7) {
                KeyCaps(keys: first)
                Text("to")
                KeyCaps(keys: last)
            }
        }
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}
