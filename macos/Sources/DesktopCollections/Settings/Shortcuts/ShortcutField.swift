import AppKit

final class ShortcutField: NSTextField {
    var onBeginRecording: (() -> Void)?
    var onEndRecording: (() -> Void)?
    var onShortcutChanged: ((KeyboardShortcut) -> Bool)?
    var onShortcutCleared: (() -> Bool)?
    var onShortcutReset: (() -> Bool)?
    private var committedValue = ""
    private var isRecording = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func becomeFirstResponder() -> Bool {
        true
    }

    override func resignFirstResponder() -> Bool {
        endRecording(restoreCommittedValue: true)
        return true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        beginRecording()
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.control, .option, .shift, .command])
        if event.keyCode == 53 && modifiers.isEmpty {
            cancelRecording()
            return
        }
        if (event.keyCode == 51 || event.keyCode == 117) && modifiers.isEmpty {
            clearShortcut(nil)
            return
        }

        guard let shortcut = KeyboardShortcut.from(event: event) else {
            NSSound.beep()
            return
        }

        guard onShortcutChanged?(shortcut) == true else {
            cancelRecording()
            return
        }

        committedValue = shortcut.displayName
        endRecording(restoreCommittedValue: false)
        window?.makeFirstResponder(nil)
    }

    func setShortcut(_ shortcut: KeyboardShortcut?) {
        committedValue = shortcut?.displayName ?? "None"
        if !isRecording {
            stringValue = committedValue
        }
    }

    @objc func clearShortcut(_ sender: Any?) {
        guard onShortcutCleared?() == true else {
            cancelRecording()
            return
        }

        committedValue = "None"
        stringValue = committedValue
        endRecording(restoreCommittedValue: false)
        window?.makeFirstResponder(nil)
    }

    @objc func resetShortcut(_ sender: Any?) {
        guard onShortcutReset?() == true else {
            cancelRecording()
            return
        }

        endRecording(restoreCommittedValue: false)
        window?.makeFirstResponder(nil)
    }

    private func configure() {
        isEditable = false
        isSelectable = false
        isBordered = true
        drawsBackground = true
        bezelStyle = .roundedBezel
        controlSize = .large
        focusRingType = .default
        alignment = .center
        font = .monospacedSystemFont(ofSize: 13, weight: .medium)
    }

    private func beginRecording() {
        guard !isRecording else {
            return
        }

        committedValue = stringValue
        isRecording = true
        stringValue = "Press shortcut..."
        textColor = .controlAccentColor
        onBeginRecording?()
    }

    private func cancelRecording() {
        endRecording(restoreCommittedValue: true)
        window?.makeFirstResponder(nil)
    }

    private func endRecording(restoreCommittedValue: Bool) {
        guard isRecording else {
            return
        }

        isRecording = false
        textColor = .labelColor
        if restoreCommittedValue {
            stringValue = committedValue
        }
        onEndRecording?()
    }
}
