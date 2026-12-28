import SwiftUI

/// Asks once what the app may do. Until then, it changes nothing.
struct OnboardingView: View {
    static let size = CGSize(width: 680, height: 680)

    @ObservedObject var model: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            SettingsPage {
                header
                choices
                privacy
            }
            Divider()
            HStack {
                Button("Privacy Statement", action: model.onOpenPrivacy)
                    .buttonStyle(.link)
                Spacer()
                Button("Quit", action: model.onQuit)
                Button("Continue") { model.onContinue(model.choices) }
                    .buttonStyle(.livelyMain)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, SettingsStyle.pageInset)
            .padding(.vertical, 16)
        }
        .buttonStyle(.lively)
        .frame(minWidth: Self.size.width, minHeight: Self.size.height)
    }

    private var header: some View {
        HStack(spacing: 18) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                .resizable()
                .interpolation(.high)
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Desktop Collections")
                    .font(.largeTitle.bold())
                Text("Group your desktops and switch all displays at once.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var choices: some View {
        SettingsSection("What the app may do", note: "You can change all of this later in the settings.") {
            SettingsBox {
                choice(
                    "Use shortcuts and the app switcher",
                    detail: "Asks macOS for the Accessibility permission, which both need.",
                    isOn: $model.choices.requestAccessibility
                )
                SettingsDivider()
                choice(
                    "Switch desktops",
                    detail: "Turns on the macOS shortcuts Switch to Desktop 1 to 16. Without them, no app can do that.",
                    isOn: $model.choices.switchDesktops
                )
                SettingsDivider()
                choice(
                    "Start at login",
                    detail: "The app has to run for its shortcuts and links to work.",
                    isOn: $model.choices.startAtLogin
                )
                SettingsDivider()
                choice(
                    "Open links in the browser and editor of the collection",
                    detail: "This app becomes your default browser and passes every link on. macOS asks you to confirm.",
                    isOn: $model.choices.routeLinks
                )
                SettingsDivider()
                choice(
                    "Remember which apps you open",
                    detail: "Apps that you use often get larger icons, and the page Activity shows your habits. All of it stays on this Mac.",
                    isOn: $model.choices.storeUsageStatistics
                )
                SettingsDivider()
                choice(
                    "Install updates automatically",
                    detail: "Looks for a new version on GitHub once a day. Without it, the app stays offline.",
                    isOn: $model.choices.installUpdates
                )
            }
        }
    }

    private func choice(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .leaning(2, 1)
        .rowHighlight()
    }

    private var privacy: some View {
        SettingsSection("Good to know") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Desktop Collections works on this Mac only, without an account, analytics or ads. To do its job, it reads your displays, Spaces, running apps and window titles.")
                Text("macOS does not let apps move windows to another Space. The switcher marks windows on an unexpected desktop instead.")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
