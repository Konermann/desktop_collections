import CoreGraphics
import Foundation

/// The keys of a shortcut of macOS that is on.
struct SystemShortcut: Hashable {
    /// Stands for a shortcut that only depends on the place of the key, not on its letter.
    static let noCharacter = UInt16.max

    var keyCode: CGKeyCode
    /// As in `CGEventFlags`.
    var modifiers: UInt64

    init(keyCode: CGKeyCode, modifiers: UInt64) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Reads what macOS has saved in its settings. Nothing if the shortcut is off.
    init?(stored: Any?) {
        guard let stored = stored as? [String: Any],
              (stored["enabled"] as? NSNumber)?.boolValue == true,
              let value = stored["value"] as? [String: Any],
              let parameters = value["parameters"] as? [NSNumber], parameters.count >= 3 else {
            return nil
        }
        self.init(keyCode: parameters[1].uint16Value, modifiers: parameters[2].uint64Value)
    }

    var stored: [String: Any] {
        [
            "enabled": true,
            "value": ["type": "standard", "parameters": [Int(Self.noCharacter), Int(keyCode), Int(modifiers)]]
        ]
    }
}

/// Where the shortcuts of macOS are. Tests have a store of their own.
protocol SystemShortcutStore {
    /// Nothing if it is off.
    func shortcut(_ id: Int) -> SystemShortcut?
    func turnOn(_ shortcuts: [Int: SystemShortcut])
}

/// The shortcuts "Switch to Desktop 1" to "16". An app can only switch desktops by pressing them, and macOS has
/// turned most of them off.
enum DesktopShortcuts {
    /// macOS has no shortcuts for more desktops.
    static let desktops = 1...16
    static var store: SystemShortcutStore = SystemShortcuts()

    private static let digits: [CGKeyCode] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]

    /// What macOS suggests in the Keyboard settings: Control+1 to 0, then Control+Option+1 to 6.
    static func standard(for desktop: Int) -> SystemShortcut? {
        guard desktops.contains(desktop) else {
            return nil
        }
        let modifiers: CGEventFlags = desktop > digits.count ? [.maskControl, .maskAlternate] : .maskControl
        return SystemShortcut(keyCode: digits[(desktop - 1) % digits.count], modifiers: modifiers.rawValue)
    }

    /// The keys that switch to a desktop now. People can choose other ones than the standard.
    static func current(for desktop: Int) -> SystemShortcut? {
        desktops.contains(desktop) ? store.shortcut(id(of: desktop)) : nil
    }

    /// Desktops that have a shortcut, but one that is off.
    static func turnedOff(among numbers: some Sequence<Int>) -> [Int] {
        Set(numbers).filter { desktops.contains($0) && current(for: $0) == nil }.sorted()
    }

    /// Leaves shortcuts alone that are on already. Returns whether macOS has accepted the others.
    @discardableResult
    static func turnOn(_ numbers: some Sequence<Int>) -> Bool {
        let missing = turnedOff(among: numbers)
        guard !missing.isEmpty else {
            return true
        }
        store.turnOn(Dictionary(uniqueKeysWithValues: missing.map { (id(of: $0), standard(for: $0)!) }))
        return turnedOff(among: missing).isEmpty
    }

    private static func id(of desktop: Int) -> Int {
        117 + desktop
    }
}
