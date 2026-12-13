import AppKit
import Foundation

enum DirectCollectionShortcutPolicy {
    enum Action: Equatable {
        case passThrough
        case consume
        case activate(Int)
    }

    private static let collectionIndexByKeyCode: [UInt16: Int] = [
        18: 0,
        19: 1,
        20: 2,
        21: 3,
        23: 4,
        22: 5,
        26: 6,
        28: 7,
        25: 8,
        29: 9
    ]
    private static let requiredModifiers: NSEvent.ModifierFlags = [.control, .option]
    private static let requiredModifierRawValue = requiredModifiers
        .intersection(.deviceIndependentFlagsMask)
        .rawValue

    static func collectionIndex(keyCode: UInt16, collectionCount: Int) -> Int? {
        guard let index = collectionIndexByKeyCode[keyCode],
              index < collectionCount else {
            return nil
        }
        return index
    }

    static func reserves(_ shortcut: KeyboardShortcut) -> Bool {
        shortcut.normalizedModifierRawValue == requiredModifierRawValue &&
            collectionIndexByKeyCode[shortcut.keyCode] != nil
    }

    static func action(
        keyCode: UInt16,
        collectionCount: Int,
        hasRequiredModifiers: Bool,
        isSyntheticDesktopSwitch: Bool,
        isKeyDown: Bool,
        isRepeat: Bool
    ) -> Action {
        guard hasRequiredModifiers,
              !isSyntheticDesktopSwitch,
              let collectionIndex = collectionIndex(
                keyCode: keyCode,
                collectionCount: collectionCount
              ) else {
            return .passThrough
        }
        guard isKeyDown, !isRepeat else {
            return .consume
        }
        return .activate(collectionIndex)
    }
}
