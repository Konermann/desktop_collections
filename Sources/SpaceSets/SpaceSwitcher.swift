import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

enum SpaceSwitcher {
    private static let controlKeyCode: CGKeyCode = 59
    private static let keyCodes: [Int: CGKeyCode] = [
        1: 18,
        2: 19,
        3: 20,
        4: 21,
        5: 23,
        6: 22,
        7: 26,
        8: 28,
        9: 25
    ]

    static func requestAccessibilityPrompt() {
        _ = isAccessibilityTrusted(prompt: true)
    }

    static func apply(configuration: DesktopConfiguration, displays: [DisplayInfo]) throws {
        guard !displays.isEmpty else {
            throw SpaceSetsError.message("No displays were detected.")
        }

        guard isAccessibilityTrusted(prompt: true) else {
            throw SpaceSetsError.message("Grant Accessibility access to SpaceSets, then try Apply again.")
        }

        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw SpaceSetsError.message("Could not create a keyboard event source.")
        }

        var seenDesktopNumbers = Set<Int>()
        var keyCodesToPost: [CGKeyCode] = []
        for display in displays {
            let desktopNumber = configuration.assignments[display.id] ?? 1
            guard let keyCode = keyCodes[desktopNumber] else {
                throw SpaceSetsError.message("Desktop \(desktopNumber) cannot be applied with the built-in shortcut method. Use desktops 1 through 9.")
            }

            if seenDesktopNumbers.insert(desktopNumber).inserted {
                keyCodesToPost.append(keyCode)
            }
        }

        postControlChord(keyCodesToPost, source: source)
    }

    private static func isAccessibilityTrusted(prompt: Bool) -> Bool {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt]
        return AXIsProcessTrustedWithOptions(options)
    }

    private static func postControlChord(_ keyCodes: [CGKeyCode], source: CGEventSource) {
        guard !keyCodes.isEmpty else {
            return
        }

        let flags: CGEventFlags = .maskControl
        postKey(controlKeyCode, keyDown: true, flags: flags, source: source)
        usleep(20_000)

        for keyCode in keyCodes {
            postKey(keyCode, keyDown: true, flags: flags, source: source)
            usleep(8_000)
        }

        usleep(30_000)

        for keyCode in keyCodes.reversed() {
            postKey(keyCode, keyDown: false, flags: flags, source: source)
            usleep(8_000)
        }

        postKey(controlKeyCode, keyDown: false, flags: [], source: source)
    }

    private static func postKey(_ keyCode: CGKeyCode, keyDown: Bool, flags: CGEventFlags, source: CGEventSource) {
        let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }
}

