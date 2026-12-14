import AppKit
import CoreGraphics
import Foundation

final class ApplicationInputSender {
    private static let newWindowKeyCode = CGKeyCode(45)

    func postNewWindowShortcut(
        for application: NSRunningApplication,
        appName: String
    ) -> Bool {
        let shortcut = CollectionWindowPolicy.newWindowShortcut(
            bundleIdentifier: application.bundleIdentifier,
            appName: appName
        )
        let flags: CGEventFlags = shortcut == .commandShiftN ?
            [.maskCommand, .maskShift] : .maskCommand
        return postKey(Self.newWindowKeyCode, flags: flags, to: application.processIdentifier)
    }

    private func postKey(
        _ keyCode: CGKeyCode,
        flags: CGEventFlags,
        to processID: pid_t
    ) -> Bool {
        // Use .privateState so physically held modifiers (e.g. Cmd/Shift during Cmd+Click)
        // never leak into synthetic shortcuts posted to the target process.
        let source = CGEventSource(stateID: .privateState)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return false
        }
        keyDown.flags = flags
        keyUp.flags = flags
        keyDown.postToPid(processID)
        keyUp.postToPid(processID)
        return true
    }
}
