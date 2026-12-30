import Foundation

/// An entry of an app's menu, as Accessibility describes it.
struct MenuEntry {
    var title: String?
    var commandChar: String?
    var commandModifiers: Int?
    var isEnabled: Bool?
}

/// Finds the command for a new window in the menus of an app, in any language.
enum ApplicationMenuCommandPolicy {
    // Carbon HIToolbox Menus.h modifier bit flags used by AXMenuItemCmdModifiers.
    static let menuNoModifiers = 0
    static let menuShiftModifier = 1 << 0
    static let menuOptionModifier = 1 << 1
    static let menuControlModifier = 1 << 2
    static let menuNoCommandModifier = 1 << 3

    private static let newWindowTitles: Set<String> = [
        "new window",
        "new browser window",
        "new finder window",
        "neues fenster",
        "neues browser-fenster",
        "neues finder-fenster",
        "nouvelle fenêtre",
        "nueva ventana",
        "nuova finestra",
        "新規ウインドウ",
        "新規ウィンドウ"
    ]

    /// The beginnings of words that stand for another kind of window.
    private static let otherWindowWords = [
        "private",
        "incognito",
        "inkognito",
        "inprivate",
        "privat",
        "guest",
        "tor",
        "profile",
        "container"
    ]
    private static let otherWindowTexts = ["プライベート", "シークレット"]

    /// - Parameters:
    ///   - items: One menu.
    ///   - submenu: Nil if an item has none. Only asked if it matters, because every question to an app takes time.
    /// - Returns: The item to press.
    static func newWindowItem<Item>(
        in items: [Item],
        shortcut: CollectionWindowShortcut,
        describe: (Item) -> MenuEntry,
        submenu: (Item) -> [Item]?
    ) -> Item? {
        let known = items.map { (item: $0, entry: describe($0)) }.filter { $0.entry.isEnabled != false }
        // The shortcut is the same in all languages.
        if let match = known.first(where: { hasNewWindowShortcut($0.entry, shortcut) }) {
            return match.item
        }
        // With several profiles, Safari has a submenu "New Window" with an item for each of them.
        for (item, entry) in known where isNewWindowTitle(entry.title) {
            guard let profiles = submenu(item) else {
                return item
            }
            let windows = profiles.map { (item: $0, entry: describe($0)) }.filter { $0.entry.isEnabled != false }
            return (windows.first { hasNewWindowShortcut($0.entry, shortcut) } ??
                windows.first { !isOtherKindOfWindow($0.entry.title) })?.item
        }
        for (item, entry) in known where entry.commandChar?.isEmpty != false {
            if let match = submenu(item)?.first(where: { hasNewWindowShortcut(describe($0), shortcut) }) {
                return match
            }
        }
        return nil
    }

    private static func hasNewWindowShortcut(_ entry: MenuEntry, _ shortcut: CollectionWindowShortcut) -> Bool {
        let modifiers = shortcut == .commandShiftN ? menuShiftModifier : menuNoModifiers
        return entry.isEnabled != false &&
            entry.commandChar?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "N" &&
            (entry.commandModifiers ?? menuNoModifiers) == modifiers &&
            !isOtherKindOfWindow(entry.title)
    }

    private static func isNewWindowTitle(_ title: String?) -> Bool {
        newWindowTitles.contains(
            normalize(title).trimmingCharacters(in: CharacterSet(charactersIn: ".…").union(.whitespacesAndNewlines))
        )
    }

    private static func isOtherKindOfWindow(_ title: String?) -> Bool {
        let title = normalize(title)
        let words = title.split { !$0.isLetter }
        return otherWindowTexts.contains(where: title.contains) ||
            otherWindowWords.contains { start in words.contains { $0.hasPrefix(start) } }
    }

    private static func normalize(_ title: String?) -> String {
        (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
