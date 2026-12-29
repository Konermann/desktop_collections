import AppKit
import SwiftUI

/// Lets the user tune how the settings move, in a small panel beside them.
final class MotionSettingsController: NSObject, ObservableObject {
    private unowned let app: AppCoordinator
    private var panel: NSPanel?
    /// What differs from the standard.
    @Published private(set) var changes: [MotionKind: MotionFeel] = [:]

    init(app: AppCoordinator) {
        self.app = app
    }

    /// Takes over what the settings say.
    func apply() {
        changes = app.settings.motion ?? [:]
        Motion.changes = changes
    }

    func feel(of kind: MotionKind) -> MotionFeel {
        changes[kind] ?? kind.standard
    }

    /// Everything that moves from now on takes the new numbers.
    func set(_ feel: MotionFeel, of kind: MotionKind) {
        let time = (feel.time * kind.stops).rounded() / kind.stops
        let feel = MotionFeel(time: time, strength: (feel.strength * 20).rounded() / 20).limited(for: kind)
        guard feel != self.feel(of: kind) else {
            return
        }
        changes[kind] = feel == kind.standard ? nil : feel
        save()
    }

    func reset(_ kind: MotionKind) {
        set(kind.standard, of: kind)
    }

    func resetAll() {
        changes = [:]
        save()
    }

    private func save() {
        Motion.changes = changes
        app.settings.motion = changes.isEmpty ? nil : changes
        app.settingsService.scheduleSave(delay: 0.5)
    }

    /// All numbers as a text, to send them to somebody or to make them the standard.
    var text: String {
        MotionKind.allCases.map { kind in
            let strength = kind.hasStrength ? ", \(kind.text(strength: feel(of: kind).strength))" : ""
            return "\(kind.title): \(kind.text(time: feel(of: kind).time))\(strength)"
        }
        .joined(separator: "\n")
    }

    func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        app.setStatus("Copied the numbers of all animations.")
    }

    // MARK: Panel

    func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        if panel.parent == nil {
            app.window.addChildWindow(panel, ordered: .above)
            panel.setFrameOrigin(Self.origin(
                of: panel.frame.size, beside: app.window.frame, on: app.window.screen?.visibleFrame ?? app.window.frame
            ))
        }
        panel.orderFront(nil)
    }

    func releasePanel() {
        panel?.close()
        panel = nil
    }

    private func makePanel() -> NSPanel {
        let view = NSHostingView(rootView: MotionPanelView(controller: self).buttonStyle(.lively))
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: view.fittingSize),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: true
        )
        panel.title = "Animations"
        panel.contentView = view
        // The settings keep the keyboard, so that everything there still reacts.
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        return panel
    }

    /// Beside the settings, or above their right edge if the display ends there.
    static func origin(of size: NSSize, beside window: NSRect, on screen: NSRect) -> NSPoint {
        let gap: CGFloat = 12
        return NSPoint(
            x: max(min(window.maxX + gap, screen.maxX - size.width - gap), screen.minX),
            y: max(min(window.maxY, screen.maxY) - size.height, screen.minY)
        )
    }
}

extension MotionSettingsController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        panel.map { app.window.removeChildWindow($0) }
    }
}
