import AppKit
import SwiftUI

/// What macOS still needs before the app can switch desktops. The settings show it above every page.
final class MissingSetup: ObservableObject {
    enum Step: Hashable {
        /// The permission to read keys and windows, which only the user can give.
        case accessibility
        /// The shortcuts that switch to a desktop, which the app can turn on.
        case shortcuts
    }

    struct Item: Identifiable, Equatable {
        let id: Step
        /// For the shortcuts.
        var desktops: [Int] = []
        /// Stays a moment, so that people see that it has worked.
        var isDone = false
    }

    static let timeToSeeSuccess: TimeInterval = 1.4

    private unowned let app: AppCoordinator
    private lazy var guide = SettingsGuide { [weak self] in
        self?.refresh()
    }
    private var timer: Timer?
    /// Tests have an answer of their own.
    var hasAccess: () -> Bool = AXIsProcessTrusted
    @Published private(set) var items: [Item] = []

    init(app: AppCoordinator) {
        self.app = app
    }

    deinit {
        timer?.invalidate()
    }

    /// Desktops that exist, but that macOS cannot switch to.
    var unreachableDesktops: [Int] {
        DesktopShortcuts.turnedOff(among: app.desktopSpaceIDByDisplayID.values.flatMap(\.keys))
    }

    // MARK: Looking

    /// The permission comes from another app, so this looks again and again while something is missing.
    func refresh() {
        let desktops = unreachableDesktops
        let missing = [hasAccess() ? nil : Item(id: .accessibility), desktops.isEmpty ? nil : Item(id: .shortcuts, desktops: desktops)]
            .compactMap { $0 }
        let done = items.filter { item in !missing.contains { $0.id == item.id } }
        for item in done where !item.isDone {
            didFinish(item.id)
        }
        let next = [Step.accessibility, .shortcuts].compactMap { step in
            missing.first { $0.id == step } ?? done.first { $0.id == step }.map { Item(id: $0.id, desktops: $0.desktops, isDone: true) }
        }
        if next != items {
            withAnimation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeInOut(duration: 0.3)) {
                items = next
            }
        }
        lookAgain(missing.contains { $0.id == .accessibility } && app.window?.isVisible == true)
    }

    private func didFinish(_ step: Step) {
        // The card can still show how to do the other step.
        if step == .accessibility {
            app.hotKeyCoordinator.installCollectionShortcuts()
            if guide.goal == .accessibility {
                guide.finish()
            }
        } else if case .shortcuts = guide.goal {
            guide.finish()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.timeToSeeSuccess) { [weak self] in
            withAnimation(.easeInOut(duration: 0.3)) {
                self?.items.removeAll { $0.id == step && $0.isDone }
            }
        }
    }

    private func lookAgain(_ isNeeded: Bool) {
        guard isNeeded != (timer != nil) else {
            return
        }
        timer?.invalidate()
        timer = isNeeded ? Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.refresh()
        } : nil
    }

    // MARK: Doing

    func perform(_ step: Step) {
        switch step {
        case .accessibility:
            // Puts the app into the list of the system settings.
            SpaceSwitcher.requestAccessibilityPrompt()
            guide.show(.accessibility)
        case .shortcuts:
            turnOnShortcuts()
        }
    }

    /// The user agrees once. From then on, new desktops get their shortcuts by themselves.
    func turnOnShortcuts() {
        app.settings.turnsOnDesktopShortcuts = true
        app.saveSettings()
        let desktops = unreachableDesktops
        if !DesktopShortcuts.turnOn(desktops) {
            guide.show(.shortcuts(desktops))
        }
        refresh()
    }

    /// Turns on what a switch needs, if the user has agreed to that.
    func prepare(for desktops: [Int]) {
        if app.settings.turnsOnDesktopShortcuts == true {
            DesktopShortcuts.turnOn(desktops)
        }
    }

    func prepare(for configuration: DesktopConfiguration, displays: [DisplayInfo]) {
        prepare(for: displays.map { configuration.assignments[$0.id] ?? 1 })
    }
}

// MARK: - View

struct MissingSetupView: View {
    private static let shape = RoundedRectangle(cornerRadius: SettingsStyle.boxRadius, style: .continuous)

    @ObservedObject var setup: MissingSetup

    var body: some View {
        VStack(spacing: 8) {
            ForEach(setup.items) { item in
                row(item).transition(.opacity)
            }
        }
        .padding(.horizontal, SettingsStyle.pageInset)
        .padding(.top, setup.items.isEmpty ? 0 : 16)
        .frame(maxWidth: .infinity)
    }

    private func row(_ item: MissingSetup.Item) -> some View {
        HStack(spacing: 12) {
            Image(systemName: item.isDone ? "checkmark" : item.id.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(item.isDone ? Color.green : .accentColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.isDone ? item.id.success : item.title)
                    .fontWeight(.medium)
                if !item.isDone {
                    Text(item.id.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            if !item.isDone {
                Button(item.id.button) { setup.perform(item.id) }
                    .buttonStyle(.livelyMain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.accentColor.opacity(0.1), in: Self.shape)
        .pointerLight(Self.shape)
    }
}

private extension MissingSetup.Item {
    var title: String {
        switch id {
        case .accessibility: "The shortcuts and the switcher do not work yet"
        case .shortcuts: "macOS cannot switch to desktop \(desktops.map(String.init).listed) yet"
        }
    }
}

private extension MissingSetup.Step {
    var symbol: String {
        switch self {
        case .accessibility: "hand.raised.fill"
        case .shortcuts: "keyboard.fill"
        }
    }

    var detail: String {
        switch self {
        case .accessibility: "They need the permission Accessibility, which lets the app read keys and windows."
        case .shortcuts: "Its own shortcuts for that are off. The app turns them on, also for new desktops."
        }
    }

    var success: String {
        switch self {
        case .accessibility: "The shortcuts and the switcher work now"
        case .shortcuts: "macOS can switch to all of your desktops"
        }
    }

    var button: String {
        switch self {
        case .accessibility: "Allow..."
        case .shortcuts: "Turn On"
        }
    }
}
