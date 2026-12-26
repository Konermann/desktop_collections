import AppKit
import SwiftUI

final class OnboardingCoordinator: NSObject, NSWindowDelegate {
    private unowned let app: AppCoordinator
    private var window: NSWindow?
    private lazy var model = OnboardingViewModel(
        onContinue: { [weak self] choices in
            self?.app.completeOnboarding(with: choices)
        },
        onQuit: {
            NSApp.terminate(nil)
        },
        onOpenPrivacy: {
            guard let url = URL(
                string: "https://github.com/\(UpdateFeed.repository)/blob/main/PRIVACY.md"
            ) else {
                return
            }
            NSWorkspace.shared.open(url)
        },
        onOpenKeyboardSettings: { [weak self] in
            self?.app.systemController.openMissionControlShortcutSettings(nil)
        }
    )

    init(app: AppCoordinator) {
        self.app = app
    }

    var isVisible: Bool {
        window?.isVisible == true
    }

    func show() {
        app.showInDockForPrimaryWindow()
        if window == nil {
            buildWindow()
        }
        guard let window else { return }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func dismiss() {
        window?.orderOut(nil)
        app.hideFromDockIfNoPrimaryWindowIsVisible()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        false
    }

    private func buildWindow() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 720),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Desktop Collections"
        window.collectionBehavior = [.moveToActiveSpace]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: OnboardingView(model: model))
        self.window = window
    }
}

private final class OnboardingViewModel: ObservableObject {
    @Published var choices = OnboardingChoices()
    let onContinue: (OnboardingChoices) -> Void
    let onQuit: () -> Void
    let onOpenPrivacy: () -> Void
    let onOpenKeyboardSettings: () -> Void

    init(
        onContinue: @escaping (OnboardingChoices) -> Void,
        onQuit: @escaping () -> Void,
        onOpenPrivacy: @escaping () -> Void,
        onOpenKeyboardSettings: @escaping () -> Void
    ) {
        self.onContinue = onContinue
        self.onQuit = onQuit
        self.onOpenPrivacy = onOpenPrivacy
        self.onOpenKeyboardSettings = onOpenKeyboardSettings
    }
}

private struct OnboardingView: View {
    @ObservedObject var model: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    Divider()
                    missionControlSetup
                    Divider()
                    Text("Choose what Desktop Collections may set up")
                        .font(.headline)

                    consentToggle(
                        title: "Enable Global Shortcuts and App Switching",
                        detail: "Asks macOS for the Accessibility permission, which the shortcuts and the switcher need.",
                        isOn: $model.choices.requestAccessibility
                    )
                    consentToggle(
                        title: "Start at Login",
                        detail: "Adds Desktop Collections to your macOS Login Items.",
                        isOn: $model.choices.startAtLogin
                    )
                    consentToggle(
                        title: "Open VS Code Links in the Editor of the Collection",
                        detail: "Opens vscode:// links in the editor that you chose for the current collection.",
                        isOn: $model.choices.routeCodeLinks
                    )
                    consentToggle(
                        title: "Store Local Activity Statistics",
                        detail: "Counts on this Mac how often you open each app, to make its icon larger. Nothing is sent.",
                        isOn: $model.choices.storeUsageStatistics
                    )
                    consentToggle(
                        title: "Install Updates Automatically",
                        detail: "Looks for a new version on GitHub once a day. Without it, the app stays offline.",
                        isOn: $model.choices.installUpdates
                    )

                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Privacy and compatibility")
                            .font(.headline)
                        Text("Desktop Collections works on this Mac only, without an account, analytics, or ads. To do its job, it reads your displays, Spaces, running apps, and window titles.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("macOS does not let apps move windows to another Space. The switcher marks windows on an unexpected desktop instead.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()
            HStack {
                Button("Privacy Statement", action: model.onOpenPrivacy)
                    .buttonStyle(.link)
                Spacer()
                Button("Quit", action: model.onQuit)
                Button("Continue") {
                    model.onContinue(model.choices)
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
        }
        .frame(minWidth: 680, minHeight: 720)
    }

    private var header: some View {
        HStack(spacing: 18) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                .resizable()
                .interpolation(.high)
                .frame(width: 82, height: 82)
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

    private var missionControlSetup: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Let macOS switch to your desktops")
                .font(.headline)
            Text("In Keyboard Settings, choose Keyboard Shortcuts > Mission Control and turn on every Switch to Desktop entry. An entry appears once its desktop exists. Use Control+1 to Control+0 for Desktops 1-10 and Control+Option+1 to Control+Option+0 for Desktops 11-20.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: model.onOpenKeyboardSettings) {
                Label("Open Keyboard Settings", systemImage: "keyboard")
            }
        }
    }

    private func consentToggle(
        title: String,
        detail: String,
        isOn: Binding<Bool>
    ) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
    }
}
