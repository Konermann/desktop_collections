import AppKit
import SwiftUI

/// A small card that stays at the window of the system settings and shows where to click there.
final class SettingsGuide {
    enum Goal: Equatable {
        case accessibility
        /// Only if macOS does not let the app turn on these shortcuts.
        case shortcuts([Int])

        fileprivate var page: URL? {
            switch self {
            case .accessibility:
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            case .shortcuts:
                URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts")
            }
        }
    }

    private static let settingsApp = "com.apple.systempreferences"
    private static let step: TimeInterval = 0.2
    /// How long the card waits for the window of the system settings, or for the way back to it.
    private static let patience: TimeInterval = 20

    /// What the card shows at the moment.
    private(set) var goal: Goal?
    /// Called while the card is open, to look whether everything is done.
    private let check: () -> Void
    private var panel: NSPanel?
    private var timer: Timer?
    private var lastSeen = Date()
    private var isFinished = false

    init(check: @escaping () -> Void) {
        self.check = check
    }

    func show(_ goal: Goal) {
        if let page = goal.page {
            NSWorkspace.shared.open(page)
        }
        close()
        self.goal = goal
        isFinished = false
        lastSeen = Date()
        let view = NSHostingView(rootView: SettingsGuideView(goal: goal, close: { [weak self] in self?.close() }))
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: view.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = view
        self.panel = panel
        timer = .scheduledTimer(withTimeInterval: Self.step, repeats: true) { [weak self] _ in
            self?.follow()
        }
    }

    /// Everything is done, so the settings of this app come back.
    func finish() {
        guard panel != nil, !isFinished else {
            return
        }
        isFinished = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.close()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func close() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        goal = nil
    }

    // MARK: Place

    private func follow() {
        check()
        guard let panel else {
            return
        }
        guard let window = Self.settingsWindow() else {
            panel.orderOut(nil)
            if Date().timeIntervalSince(lastSeen) > Self.patience {
                close()
            }
            return
        }
        lastSeen = Date()
        panel.setFrameOrigin(Self.origin(of: panel.frame.size, at: window, on: NSScreen.screens.map(\.visibleFrame)))
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    /// Below the right part of the window, where the pages are, or inside of it if there is no space below.
    static func origin(of size: NSSize, at window: NSRect, on screens: [NSRect]) -> NSPoint {
        let listWidth = min(window.width * 0.32, 230)
        let x = window.minX + listWidth + (window.width - listWidth - size.width) / 2
        let below = window.minY - size.height - 10
        let screen = screens.first { $0.contains(NSPoint(x: window.midX, y: window.midY)) } ?? window
        return NSPoint(x: x.rounded(), y: (below >= screen.minY ? below : window.minY + 14).rounded())
    }

    /// Where the window of the system settings is, if it is on the screen.
    private static func settingsWindow() -> NSRect? {
        guard let process = NSRunningApplication.runningApplications(withBundleIdentifier: settingsApp).first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let top = NSScreen.screens.first?.frame.maxY else {
            return nil
        }
        let frames = windows
            .filter { $0[kCGWindowOwnerPID as String] as? pid_t == process.processIdentifier && $0[kCGWindowLayer as String] as? Int == 0 }
            .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
        // A sheet is a window too, but smaller.
        return frames.max { $0.width * $0.height < $1.width * $1.height }.map {
            NSRect(x: $0.minX, y: top - $0.maxY, width: $0.width, height: $0.height)
        }
    }
}

// MARK: - View

struct SettingsGuideView: View {
    let goal: SettingsGuide.Goal
    let close: () -> Void
    @State private var isOn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer(minLength: 16)
                Button(action: close) {
                    Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            switch goal {
            case .accessibility:
                picture(icon: Image(nsImage: NSApp.applicationIconImage), "Desktop Collections")
            case .shortcuts(let desktops):
                HStack(spacing: 8) {
                    place("Keyboard Shortcuts...")
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    place("Mission Control")
                }
                picture(icon: nil, "Switch to Desktop \(desktops.map(String.init).listed)")
            }
        }
        .padding(16)
        .frame(width: 340)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1.5))
        .task {
            // Shows again and again what to do.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_100_000_000)
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                    isOn.toggle()
                }
            }
        }
    }

    private var title: String {
        switch goal {
        case .accessibility: "Turn this on in the list above"
        case .shortcuts: "Turn this on in the settings above"
        }
    }

    private func place(_ name: String) -> some View {
        Text(name)
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    /// Looks like the row in the system settings.
    private func picture(icon: Image?, _ name: String) -> some View {
        HStack(spacing: 10) {
            if let icon {
                icon.resizable().frame(width: 26, height: 26)
            }
            Text(name)
            Spacer(minLength: 12)
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? Color.accentColor : Color.primary.opacity(0.18))
                Circle().fill(.white).padding(2).shadow(radius: 0.5)
            }
            .frame(width: 34, height: 20)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "hand.point.up.left.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.primary, Color.accentColor)
                    .offset(x: 10, y: 14)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }
}
