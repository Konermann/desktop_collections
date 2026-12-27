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
    private static let controlKeyCode: CGKeyCode = 59
    private static let optionKeyCode: CGKeyCode = 58
    private struct DesktopShortcut: Hashable {
        var keyCode: CGKeyCode
        var usesOption: Bool
    }
    private static let digitKeyCodes: [Int: CGKeyCode] = [
        1: 18,
        2: 19,
        3: 20,
        4: 21,
        5: 23,
        6: 22,
        7: 26,
        8: 28,
        9: 25,
        0: 29
    ]

    static func requestAccessibilityPrompt() {
        _ = isAccessibilityTrusted(prompt: true)
    }

    static func desktopShortcutDescriptor(forDesktopNumber desktopNumber: Int) -> (keyCode: CGKeyCode, usesOption: Bool)? {
        guard let shortcut = shortcut(forDesktopNumber: desktopNumber) else {
            return nil
        }
        return (shortcut.keyCode, shortcut.usesOption)
    }

    /// macOS has the shortcut of a new desktop turned off.
    static func isShortcutOn(forDesktopNumber desktopNumber: Int) -> Bool {
        let shortcuts = CFPreferencesCopyAppValue(
            "AppleSymbolicHotKeys" as CFString,
            "com.apple.symbolichotkeys" as CFString
        ) as? [String: Any]
        let shortcut = shortcuts?[String(117 + desktopNumber)] as? [String: Any]
        return (shortcut?["enabled"] as? NSNumber)?.boolValue ?? false
    }

    /// Displays whose shortcuts share the same modifiers, so they can be pressed together.
    /// Leaves out displays on desktops that have no shortcut.
    static func modifierSeparatedDisplayBatches(
        configuration: DesktopConfiguration,
        displays: [DisplayInfo]
    ) -> [[DisplayInfo]] {
        [false, true].map { usesOption in
            displays.filter {
                shortcut(forDesktopNumber: configuration.assignments[$0.id] ?? 1)?.usesOption == usesOption
            }
        }.filter { !$0.isEmpty }
    }

    /// Desktops that macOS offers no shortcut for.
    static func unreachableDesktops(configuration: DesktopConfiguration, displays: [DisplayInfo]) -> [Int] {
        displays.map { configuration.assignments[$0.id] ?? 1 }
            .filter { shortcut(forDesktopNumber: $0) == nil }
            .sorted()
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
            throw DesktopCollectionsError.message("macOS has shortcuts for desktops 1 to 20 only.")
        }
        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw DesktopCollectionsError.message("Could not create a keyboard event source.")
        }

        let chords = displayBatches.map { displays in
            Set(displays.compactMap { shortcut(forDesktopNumber: configuration.assignments[$0.id] ?? 1) })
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

    private static func shortcut(forDesktopNumber desktopNumber: Int) -> DesktopShortcut? {
        if (1...9).contains(desktopNumber),
           let keyCode = digitKeyCodes[desktopNumber] {
            return DesktopShortcut(keyCode: keyCode, usesOption: false)
        }

        if desktopNumber == 10,
           let keyCode = digitKeyCodes[0] {
            return DesktopShortcut(keyCode: keyCode, usesOption: false)
        }

        if (11...19).contains(desktopNumber),
           let keyCode = digitKeyCodes[desktopNumber - 10] {
            return DesktopShortcut(keyCode: keyCode, usesOption: true)
        }

        if desktopNumber == 20,
           let keyCode = digitKeyCodes[0] {
            return DesktopShortcut(keyCode: keyCode, usesOption: true)
        }

        return nil
    }

    private static func postShortcutChord(_ shortcuts: [DesktopShortcut], source: CGEventSource) {
        guard !shortcuts.isEmpty else {
            return
        }

        let usesOption = shortcuts.contains { $0.usesOption }
        let flags: CGEventFlags = usesOption ? [.maskControl, .maskAlternate] : .maskControl
        postKey(controlKeyCode, keyDown: true, flags: flags, source: source)
        if usesOption {
            postKey(optionKeyCode, keyDown: true, flags: flags, source: source)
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

        if usesOption {
            postKey(optionKeyCode, keyDown: false, flags: .maskControl, source: source)
        }
        postKey(controlKeyCode, keyDown: false, flags: [], source: source)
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
