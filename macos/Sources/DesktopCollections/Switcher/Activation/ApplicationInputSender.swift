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

    func postURLInCurrentTab(_ url: URL, to processID: pid_t) -> Bool {
        guard postKey(CGKeyCode(37), flags: .maskCommand, to: processID),
              postText(url.absoluteString, to: processID) else {
            return false
        }
        return postKey(CGKeyCode(36), flags: [], to: processID)
    }

    private func postKey(
        _ keyCode: CGKeyCode,
        flags: CGEventFlags,
        to processID: pid_t
    ) -> Bool {
        let source = CGEventSource(stateID: .combinedSessionState)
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

    private func postText(_ text: String, to processID: pid_t) -> Bool {
        let characters = Array(text.utf16)
        guard !characters.isEmpty,
              let event = CGEvent(
                  keyboardEventSource: CGEventSource(stateID: .combinedSessionState),
                  virtualKey: CGKeyCode(0),
                  keyDown: true
              ) else {
            return false
        }
        characters.withUnsafeBufferPointer { buffer in
            guard let baseAddress = buffer.baseAddress else {
                return
            }
            event.keyboardSetUnicodeString(
                stringLength: buffer.count,
                unicodeString: baseAddress
            )
        }
        event.postToPid(processID)
        return true
    }
}
