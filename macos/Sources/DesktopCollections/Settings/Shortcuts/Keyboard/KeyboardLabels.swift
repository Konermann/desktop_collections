import AppKit
import Carbon

/// What is printed on the keys of the keyboard that is in use.
struct KeyboardLabels: Equatable {
    let keyboardType: UInt32
    let shape: KeyboardPlan.Shape
    private let texts: [UInt16: String]

    /// The keyboard that was used last. It can have another shape than the built-in one.
    static func current() -> KeyboardLabels {
        KeyboardLabels(keyboardType: CGEventSource(stateID: .hidSystemState)?.keyboardType ?? 0)
    }

    init(keyboardType: UInt32) {
        self.keyboardType = keyboardType
        shape = KeyboardPlan.Shape(keyboardType: keyboardType)
        var texts = Self.symbols
        let layout = Self.layout()
        for code in KeyboardPlan(shape).keys.map(\.id) where texts[code] == nil {
            texts[code] = layout.flatMap { Self.text(of: code, in: $0, keyboardType: keyboardType) }
                ?? KeyboardShortcut.namedKeyName(for: code)
        }
        self.texts = texts
    }

    subscript(code: UInt16) -> String? {
        texts[code]
    }

    private static let symbols: [UInt16: String] = [
        KeyCode.escape: "esc", KeyCode.tab: "⇥", KeyCode.capsLock: "⇪", KeyCode.shift: "⇧", KeyCode.rightShift: "⇧",
        KeyCode.returnKey: "↩", KeyCode.delete: "⌫", KeyCode.function: "fn", KeyCode.control: "⌃",
        KeyCode.option: "⌥", KeyCode.rightOption: "⌥", KeyCode.command: "⌘", KeyCode.rightCommand: "⌘",
        KeyCode.left: "←", KeyCode.right: "→", KeyCode.up: "↑", KeyCode.down: "↓", KeyCode.space: "", KeyCode.power: "",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 102: "英数", 104: "かな"
    ]

    /// The layout that the user has chosen, for example German. Input methods for Chinese or Japanese have one too.
    private static func layout() -> Data? {
        for source in [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()] {
            guard let source = source?.takeRetainedValue(),
                  let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
                continue
            }
            return Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        }
        return nil
    }

    private static func text(of code: UInt16, in layout: Data, keyboardType: UInt32) -> String? {
        let text: String? = layout.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else {
                return nil
            }
            var deadKeys: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(
                layout, code, UInt16(kUCKeyActionDisplay), 0, keyboardType,
                OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length, &characters
            )
            return status == noErr ? String(utf16CodeUnits: characters, count: length) : nil
        }
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)), !text.isEmpty else {
            return nil
        }
        // A keyboard has "ß", not "SS".
        let large = text.uppercased()
        return large.count == text.count ? large : text
    }
}
