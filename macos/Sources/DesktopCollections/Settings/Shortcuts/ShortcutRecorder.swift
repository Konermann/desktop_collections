import SwiftUI

/// Waits for a new shortcut after a click. Lies on top of the drawn keys and draws nothing itself.
struct ShortcutRecorder: NSViewRepresentable {
    let title: String
    @Binding var isRecording: Bool
    let record: (KeyboardShortcut) -> Void
    let clear: () -> Void

    func makeNSView(context: Context) -> ShortcutRecorderView {
        ShortcutRecorderView()
    }

    func updateNSView(_ view: ShortcutRecorderView, context: Context) {
        view.onRecordingChanged = { isRecording = $0 }
        view.onShortcut = record
        view.onClear = clear
        view.setAccessibilityLabel(title)
    }
}

final class ShortcutRecorderView: NSView {
    var onRecordingChanged: ((Bool) -> Void)?
    var onShortcut: ((KeyboardShortcut) -> Void)?
    var onClear: (() -> Void)?

    private(set) var isRecording = false {
        didSet {
            if isRecording != oldValue {
                onRecordingChanged?(isRecording)
            }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityHelp("Press it, then press the new keys.")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Starting and ending

    override var acceptsFirstResponder: Bool {
        true
    }

    override var focusRingMaskBounds: NSRect {
        bounds
    }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        isRecording = true
    }

    override func accessibilityPerformPress() -> Bool {
        window?.makeFirstResponder(self)
        isRecording = true
        return true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        return super.resignFirstResponder()
    }

    private func end() {
        isRecording = false
        window?.makeFirstResponder(nil)
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        if isRecording {
            record(event)
        } else if [KeyCode.space, KeyCode.returnKey].contains(event.keyCode) {
            isRecording = true
        } else {
            super.keyDown(with: event)
        }
    }

    /// Shortcuts with Command would reach the menu otherwise.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        record(event)
        return true
    }

    private func record(_ event: NSEvent) {
        let hasModifiers = !event.modifierFlags.intersection([.control, .option, .shift, .command]).isEmpty
        switch event.keyCode {
        case KeyCode.escape where !hasModifiers:
            end()
        case KeyCode.delete where !hasModifiers, KeyCode.forwardDelete where !hasModifiers:
            onClear?()
            end()
        default:
            guard let shortcut = KeyboardShortcut.from(event: event) else {
                NSSound.beep()
                return
            }
            onShortcut?(shortcut)
            end()
        }
    }

    private enum KeyCode {
        static let returnKey: UInt16 = 36
        static let space: UInt16 = 49
        static let delete: UInt16 = 51
        static let escape: UInt16 = 53
        static let forwardDelete: UInt16 = 117
    }
}
