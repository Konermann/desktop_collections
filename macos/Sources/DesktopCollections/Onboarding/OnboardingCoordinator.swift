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
            self?.app.systemController.openKeyboardSettings()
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
            contentRect: NSRect(origin: .zero, size: OnboardingView.size),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Desktop Collections"
        window.collectionBehavior = [.moveToActiveSpace]
        window.isReleasedWhenClosed = false
        window.delegate = self
        let view = NSHostingView(rootView: OnboardingView(model: model))
        view.sizingOptions = []
        window.contentView = view
        self.window = window
    }
}

final class OnboardingViewModel: ObservableObject {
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
