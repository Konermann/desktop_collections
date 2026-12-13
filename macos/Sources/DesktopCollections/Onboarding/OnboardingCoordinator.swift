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
                string: "https://github.com/Konermann/desktop-collections/blob/main/PRIVACY.md"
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
                        detail: "Requests Accessibility access so shortcuts and the collection-aware app switcher work everywhere.",
                        isOn: $model.choices.requestAccessibility
                    )
                    consentToggle(
                        title: "Start at Login",
                        detail: "Adds Desktop Collections to your macOS Login Items.",
                        isOn: $model.choices.startAtLogin
                    )
                    consentToggle(
                        title: "Route VS Code Links by Collection",
                        detail: "Registers Desktop Collections for vscode:// links and forwards them to your chosen editor.",
                        isOn: $model.choices.routeCodeLinks
                    )
                    consentToggle(
                        title: "Store Local Activity Statistics",
                        detail: "Stores bounded app-use counts on this Mac to improve app-switcher sizing. No telemetry is sent.",
                        isOn: $model.choices.storeUsageStatistics
                    )

                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Privacy and compatibility")
                            .font(.headline)
                        Text("Desktop Collections works locally and has no account, analytics, advertising, or remote service. It inspects displays, Spaces, running apps, and window metadata to provide its features.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Native-Space window movement is unavailable on recent macOS versions. The app reports a suggested destination instead.")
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
                Text("Keep one coordinated desktop collection across all of your displays.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var missionControlSetup: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Required macOS shortcut setup")
                .font(.headline)
            Text("Create the needed desktops first. Then open Keyboard Settings, choose Keyboard Shortcuts > Mission Control, and enable every Switch to Desktop entry. Use Control+1 through Control+0 for Desktops 1-10 and add Option for Desktops 11-20.")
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
        }
        .toggleStyle(.switch)
    }
}
