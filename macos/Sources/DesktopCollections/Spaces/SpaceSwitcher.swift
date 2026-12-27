import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

enum SpaceSwitcher {
    static let syntheticDesktopShortcutEventMarker: Int64 = 0x44434F4C4C
    private static let postingQueue = DispatchQueue(
        label: "io.github.konermann.desktopcollections.space-switcher",
        qos: .userInteractive
    )
    private static let modifierKeys: [(flag: CGEventFlags, keyCode: CGKeyCode)] = [
        (.maskControl, 59),
        (.maskAlternate, 58),
        (.maskShift, 56),
        (.maskCommand, 55)
    ]

    static func requestAccessibilityPrompt() {
        _ = isAccessibilityTrusted(prompt: true)
    }

    /// Displays whose shortcuts share the same modifiers, so they can be pressed together.
    /// Leaves out displays on desktops that have no shortcut.
    static func modifierSeparatedDisplayBatches(
        configuration: DesktopConfiguration,
        displays: [DisplayInfo]
    ) -> [[DisplayInfo]] {
        let shortcuts = displays.map { DesktopShortcuts.current(for: configuration.assignments[$0.id] ?? 1) }
        return Set(shortcuts.compactMap { $0?.modifiers }).sorted().map { modifiers in
            zip(displays, shortcuts).filter { $0.1?.modifiers == modifiers }.map(\.0)
        }
    }

    /// Why the app cannot switch to some desktops of a collection. Nothing if it reaches all of them.
    static func problem(with configuration: DesktopConfiguration, displays: [DisplayInfo]) -> String? {
        let desktops = Set(displays.map { configuration.assignments[$0.id] ?? 1 })
        let last = DesktopShortcuts.desktops.upperBound
        let beyond = desktops.filter { $0 > last }.sorted()
        guard beyond.isEmpty else {
            return "The app cannot switch to desktop \(beyond.map(String.init).listed), because macOS has shortcuts for \(last) desktops only."
        }
        let off = DesktopShortcuts.turnedOff(among: desktops)
        return off.isEmpty ? nil : "macOS cannot switch to desktop \(off.map(String.init).listed) yet, because its shortcuts are off."
    }

    static func apply(
        configuration: DesktopConfiguration,
        displays: [DisplayInfo]
    ) throws {
        guard !displays.isEmpty else {
            throw DesktopCollectionsError.message("No displays were detected.")
        }

        guard isAccessibilityTrusted(prompt: true) else {
            throw DesktopCollectionsError.message("Grant Accessibility access to Desktop Collections, then try Apply again.")
        }

        let displayBatches = modifierSeparatedDisplayBatches(configuration: configuration, displays: displays)
        guard !displayBatches.isEmpty else {
            let problem = problem(with: configuration, displays: displays)
            throw DesktopCollectionsError.message(problem ?? "The app cannot switch to these desktops.")
        }
        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw DesktopCollectionsError.message("Could not create a keyboard event source.")
        }

        let chords = displayBatches.map { displays in
            Set(displays.compactMap { DesktopShortcuts.current(for: configuration.assignments[$0.id] ?? 1) })
                .sorted { $0.keyCode < $1.keyCode }
        }
        // Holding the keys takes up to a tenth of a second, which the main thread must not wait for.
        postingQueue.async {
            chords.forEach { postShortcutChord($0, source: source) }
        }
    }

    private static func isAccessibilityTrusted(prompt: Bool) -> Bool {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt]
        return AXIsProcessTrustedWithOptions(options)
    }

    /// All shortcuts have the same modifiers.
    private static func postShortcutChord(_ shortcuts: [SystemShortcut], source: CGEventSource) {
        guard let first = shortcuts.first else {
            return
        }

        let flags = CGEventFlags(rawValue: first.modifiers)
        let modifiers = modifierKeys.filter { flags.contains($0.flag) }
        for modifier in modifiers {
            postKey(modifier.keyCode, keyDown: true, flags: flags, source: source)
        }
        usleep(20_000)

        for shortcut in shortcuts {
            postKey(shortcut.keyCode, keyDown: true, flags: flags, source: source)
            usleep(8_000)
        }

        usleep(30_000)

        for shortcut in shortcuts.reversed() {
            postKey(shortcut.keyCode, keyDown: false, flags: flags, source: source)
            usleep(8_000)
        }

        var held = flags
        for modifier in modifiers.reversed() {
            held.remove(modifier.flag)
            postKey(modifier.keyCode, keyDown: false, flags: held, source: source)
        }
    }

    private static func postKey(_ keyCode: CGKeyCode, keyDown: Bool, flags: CGEventFlags, source: CGEventSource) {
        let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown)
        event?.flags = flags
        event?.setIntegerValueField(
            .eventSourceUserData,
            value: syntheticDesktopShortcutEventMarker
        )
        event?.post(tap: .cghidEventTap)
    }
}
