import AppKit
import Carbon
import Foundation

struct RoutedApplicationReference: Codable, Equatable {
    var id: String
    var name: String
    var bundlePath: String?
}

typealias LinkBrowserReference = RoutedApplicationReference

struct AppLinkTarget: Codable, Equatable, Identifiable {
    var id: UUID
    var application: RoutedApplicationReference
}

struct DesktopConfiguration: Codable, Equatable {
    var id: UUID
    var name: String
    var assignments: [String: Int]
    var preferredBrowser: LinkBrowserReference? = nil
    var preferredCodeEditor: RoutedApplicationReference? = nil
    /// Which color the settings give it. Stays the same when other collections come and go.
    var colorNumber: Int? = nil

    static func unusedColorNumber(beside collections: [DesktopConfiguration]) -> Int {
        let used = Set(collections.compactMap(\.colorNumber))
        return (0...collections.count).first { !used.contains($0) } ?? 0
    }
}

/// How somebody has arranged the bubbles in the settings. It looks the same in windows of other sizes.
struct BubblePlaces: Codable, Equatable {
    /// The middle of a bubble, as parts of the area from the upper left corner.
    struct Place: Codable, Equatable {
        var x: Double
        var y: Double
    }

    /// By collection, `quickAccess`, `searchOnly`, `hidden` and `unsorted`.
    var places: [String: Place]
    /// How large an app is with the space around it, compared with the side of a square that is as large as the area.
    var appSize: Double
}

struct KeyboardShortcut: Codable, Equatable {
    var keyCode: UInt16
    var modifierRawValue: UInt
    var keyName: String

    static let defaultPrevious = KeyboardShortcut(
        keyCode: 123,
        modifierRawValue: shortcutModifiers([.control, .option]).rawValue,
        keyName: "Left"
    )
    static let defaultNext = KeyboardShortcut(
        keyCode: 124,
        modifierRawValue: shortcutModifiers([.control, .option]).rawValue,
        keyName: "Right"
    )
    static let defaultShow = KeyboardShortcut(
        keyCode: 126,
        modifierRawValue: shortcutModifiers([.control, .option]).rawValue,
        keyName: "Up"
    )
    static let defaultRestore = KeyboardShortcut(
        keyCode: 125,
        modifierRawValue: shortcutModifiers([.control, .option]).rawValue,
        keyName: "Down"
    )
    static let defaultWindowSwitcher = KeyboardShortcut(
        keyCode: 48,
        modifierRawValue: shortcutModifiers([.option]).rawValue,
        keyName: "Tab"
    )
    var displayName: String {
        var parts: [String] = []
        let modifiers = NSEvent.ModifierFlags(rawValue: modifierRawValue)
        if modifiers.contains(.control) {
            parts.append("Control")
        }
        if modifiers.contains(.option) {
            parts.append("Option")
        }
        if modifiers.contains(.shift) {
            parts.append("Shift")
        }
        if modifiers.contains(.command) {
            parts.append("Command")
        }
        parts.append(keyName)
        return parts.joined(separator: "+")
    }

    /// As printed on the keyboard of a Mac. A shortcut with only one modifier also shows its name.
    var keyCaps: [String] {
        let modifiers = NSEvent.ModifierFlags(rawValue: modifierRawValue)
        let names: [(NSEvent.ModifierFlags, String, String)] = [
            (.control, "⌃", "Control"),
            (.option, "⌥", "Option"),
            (.shift, "⇧", "Shift"),
            (.command, "⌘", "Command")
        ]
        let used = names.filter { modifiers.contains($0.0) }
        let caps = used.map { used.count == 1 ? "\($0.1) \($0.2)" : $0.1 }
        let arrows = ["Left": "←", "Right": "→", "Up": "↑", "Down": "↓"]
        return caps + [arrows[keyName] ?? keyName]
    }

    var carbonModifierFlags: UInt32 {
        var flags: UInt32 = 0
        let modifiers = NSEvent.ModifierFlags(rawValue: modifierRawValue)
        if modifiers.contains(.control) {
            flags |= UInt32(controlKey)
        }
        if modifiers.contains(.option) {
            flags |= UInt32(optionKey)
        }
        if modifiers.contains(.shift) {
            flags |= UInt32(shiftKey)
        }
        if modifiers.contains(.command) {
            flags |= UInt32(cmdKey)
        }
        return flags
    }

    static func from(event: NSEvent) -> KeyboardShortcut? {
        let modifiers = event.modifierFlags.intersection(shortcutModifiersMask)
        guard !modifiers.isEmpty else {
            return nil
        }

        return KeyboardShortcut(
            keyCode: UInt16(event.keyCode),
            modifierRawValue: modifiers.rawValue,
            keyName: keyName(for: event)
        )
    }

    func matches(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(Self.shortcutModifiersMask)
        return event.keyCode == keyCode && modifiers.rawValue == normalizedModifierRawValue
    }

    func conflicts(with other: KeyboardShortcut) -> Bool {
        keyCode == other.keyCode && normalizedModifierRawValue == other.normalizedModifierRawValue
    }

    var normalizedModifierRawValue: UInt {
        NSEvent.ModifierFlags(rawValue: modifierRawValue)
            .intersection(Self.shortcutModifiersMask)
            .rawValue
    }

    private static let shortcutModifiersMask = shortcutModifiers([.control, .option, .shift, .command])

    private static func shortcutModifiers(_ flags: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        flags.intersection(.deviceIndependentFlagsMask)
    }

    static func namedKeyName(for keyCode: UInt16) -> String? {
        namedKeys[keyCode]
    }

    private static func keyName(for event: NSEvent) -> String {
        if let name = namedKeys[event.keyCode] {
            return name
        }

        if let characters = event.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespacesAndNewlines),
           !characters.isEmpty {
            return characters.uppercased()
        }

        return "Key \(event.keyCode)"
    }

    private static let namedKeys: [UInt16: String] = [
        0: "A",
        1: "S",
        2: "D",
        3: "F",
        4: "H",
        5: "G",
        6: "Z",
        7: "X",
        8: "C",
        9: "V",
        11: "B",
        12: "Q",
        13: "W",
        14: "E",
        15: "R",
        16: "Y",
        17: "T",
        18: "1",
        19: "2",
        20: "3",
        21: "4",
        22: "6",
        23: "5",
        24: "=",
        25: "9",
        26: "7",
        27: "-",
        28: "8",
        29: "0",
        30: "]",
        31: "O",
        32: "U",
        33: "[",
        34: "I",
        35: "P",
        36: "Return",
        37: "L",
        38: "J",
        40: "K",
        41: ";",
        42: "\\",
        43: ",",
        44: "/",
        45: "N",
        46: "M",
        47: ".",
        48: "Tab",
        49: "Space",
        50: "`",
        51: "Delete",
        53: "Esc",
        64: "F17",
        76: "Enter",
        79: "F18",
        80: "F19",
        90: "F20",
        96: "F5",
        97: "F6",
        98: "F7",
        99: "F3",
        100: "F8",
        101: "F9",
        103: "F11",
        105: "F13",
        106: "F16",
        107: "F14",
        109: "F10",
        111: "F12",
        113: "F15",
        115: "Home",
        116: "Page Up",
        117: "Forward Delete",
        118: "F4",
        119: "End",
        120: "F2",
        121: "Page Down",
        122: "F1",
        123: "Left",
        124: "Right",
        125: "Down",
        126: "Up"
    ]
}

struct AppSettings: Codable {
    var onboardingVersion: Int? = nil
    var selectedConfigurationID: UUID?
    var configurations: [DesktopConfiguration]
    /// Without it, the app arranges the bubbles itself.
    var bubblePlaces: BubblePlaces? = nil
    var previousShortcut: KeyboardShortcut? = nil
    var nextShortcut: KeyboardShortcut? = nil
    var showShortcut: KeyboardShortcut? = nil
    var restoreShortcut: KeyboardShortcut? = nil
    var windowSwitcherShortcut: KeyboardShortcut? = nil
    var disabledShortcuts: [ShortcutKind]? = nil
    var switcherBlocklist: [SwitcherBlockedApp]? = nil
    var switcherCollectionApps: [String: [SwitcherKnownApp]]? = nil
    /// Apps with a window of their own in each collection, besides browsers and Finder.
    var switcherWindowPerCollectionApps: [SwitcherKnownApp]? = nil
    /// Browsers and file managers that the user has turned this off for.
    var switcherSharedWindowApps: [SwitcherKnownApp]? = nil
    var switcherApplyCollectionWhileBrowsing: Bool? = nil
    var switcherEverywhereAppsDisplayMode: SwitcherEverywhereAppsDisplayMode? = nil
    var switcherReopenRunningAppsWithoutWindows: Bool? = nil
    var switcherAdaptiveAppSizing: Bool? = nil
    var switcherFitIconSizesToAvailableSpace: Bool? = nil
    var switcherUsageIconSizeRange: SwitcherIconSizeRange? = nil
    var switcherFitToSpaceIconSizeRange: SwitcherIconSizeRange? = nil
    var switcherUsageTrackingEnabled: Bool? = nil
    var switcherConnectQuickAccessDuplicates: Bool? = nil
    var switcherSearchAllCollections: Bool? = nil
    var switcherAppDisplayNames: [String: String]? = nil
    var spacesMissionControlWaitTime: Double? = nil
    var linkRoutingFallbackBrowser: LinkBrowserReference? = nil
    var linkRoutingPreferredBrowserFamily: String? = nil
    var linkRoutingUseAnyAssignedBrowserFallback: Bool? = nil
    var codeLinkRoutingEnabled: Bool? = nil
    /// The app that opened `vscode` links before this app took over.
    var codeLinkRoutingFallbackEditor: RoutedApplicationReference? = nil
    /// The same for the other editor links, by scheme.
    var codeLinkRoutingPreviousEditors: [String: RoutedApplicationReference]? = nil
    var appLinkTargets: [AppLinkTarget]? = nil
    var sanitizeIncomingAppLinks: Bool? = nil
    var monitorNames: [String: String]? = nil
    var desktopNames: [String: String]? = nil
    var automaticallyManageSpacesForCollections: Bool? = nil
    /// Whether the user has agreed that the app turns on the macOS shortcuts for desktops.
    var turnsOnDesktopShortcuts: Bool? = nil
    var automaticUpdatesEnabled: Bool? = nil
    /// How the settings move, where the user wants it different from the standard.
    var motion: [MotionKind: MotionFeel]? = nil
}

/// `AppSettings` decodes through these. A choice that only a newer version knows is ignored,
/// because one unknown word must not cost someone all their collections.
extension KeyedDecodingContainer {
    func decodeIfPresent(
        _ type: SwitcherEverywhereAppsDisplayMode.Type,
        forKey key: Key
    ) throws -> SwitcherEverywhereAppsDisplayMode? {
        try decodeIfPresent(String.self, forKey: key).flatMap(SwitcherEverywhereAppsDisplayMode.init)
    }

    func decodeIfPresent(_ type: [ShortcutKind].Type, forKey key: Key) throws -> [ShortcutKind]? {
        try decodeIfPresent([String].self, forKey: key)?.compactMap(ShortcutKind.init)
    }

    func decodeIfPresent(_ type: [MotionKind: MotionFeel].Type, forKey key: Key) throws -> [MotionKind: MotionFeel]? {
        try decodeIfPresent([String: [String: Double]].self, forKey: key).map { saved in
            Dictionary(uniqueKeysWithValues: saved.compactMap { name, numbers in
                MotionKind(rawValue: name).map { kind in
                    let (time, strength) = (numbers["time"] ?? kind.standard.time, numbers["strength"] ?? 1)
                    return (kind, MotionFeel(time: time, strength: strength).limited(for: kind))
                }
            })
        }
    }
}

enum SwitcherEverywhereAppsDisplayMode: String, Codable, CaseIterable {
    case hidden
    case mergedIntoCollections
    case separateTopRow

    var title: String {
        switch self {
        case .hidden: "Only in search"
        case .mergedIntoCollections: "In every collection"
        case .separateTopRow: "Own row"
        }
    }

    var help: String {
        switch self {
        case .hidden: "The apps of Quick Access show up when you type their name."
        case .mergedIntoCollections: "The apps of Quick Access are part of every collection."
        case .separateTopRow: "Quick Access has its own row at the top."
        }
    }
}

struct SwitcherBlockedApp: Codable, Equatable {
    var id: String
    var name: String
}

struct SwitcherKnownApp: Codable, Equatable {
    var id: String
    var name: String
}

struct SwitcherItem {
    var id: String
    var name: String
    var application: NSRunningApplication?
    var launchURL: URL?
    var iconPath: String?
    var collectionRole: SwitcherItemCollectionRole = .assigned
    var searchTargetConfigurationID: UUID?
    /// Names of the collections it belongs to. Only known if it has a window in another one.
    var homeCollections: [String] = []
    var showsEverywhereOpenWindowAccent = false
    var openWindowConfigurationIDs: Set<UUID> = []

    var isRunning: Bool {
        application != nil
    }

    var dedupeKey: String {
        if let application {
            return "pid:\(application.facts.processID)"
        }
        return "id:\(id)"
    }
}

enum SwitcherItemCollectionRole: Equatable {
    case assigned
    case everywhereMirror
    case everywhereWindow
    case unexpectedlyPresent
    case searchOnly
    /// It runs, but the user has not put it anywhere.
    case unsorted
}

struct SwitcherCollectionRow {
    enum Kind {
        case collection
        case quickAccess
        /// The running apps that the user has not put anywhere, as if they were a collection before the first one.
        case unsorted
    }

    var configurationIndex: Int
    var configuration: DesktopConfiguration
    var items: [SwitcherItem]
    var kind = Kind.collection

    var isCollection: Bool {
        kind == .collection
    }

    var isEverywhereRow: Bool {
        kind == .quickAccess
    }

    static let quickAccessID = UUID(uuidString: "8BB8D0BF-F9DF-4A44-86DE-56B0D61B0C57")!
    /// Also the name of the bubble in the settings.
    static let unsortedName = "Not sorted yet"
    private static let unsortedID = UUID(uuidString: "3D3F6A5B-6C0E-4B62-9C0B-0C5B0D2B7E10")!

    static func quickAccess(_ items: [SwitcherItem]) -> Self {
        special(.quickAccess, id: quickAccessID, name: "Quick Access", items: items)
    }

    static func unsorted(_ items: [SwitcherItem]) -> Self {
        special(.unsorted, id: unsortedID, name: unsortedName, items: items)
    }

    private static func special(_ kind: Kind, id: UUID, name: String, items: [SwitcherItem]) -> Self {
        Self(
            configurationIndex: -1,
            configuration: DesktopConfiguration(id: id, name: name, assignments: [:]),
            items: items,
            kind: kind
        )
    }
}

extension [SwitcherCollectionRow] {
    /// The running apps that the user has not put anywhere.
    var unsortedItems: [SwitcherItem] {
        first { $0.kind == .unsorted }?.items ?? []
    }
}

struct DisplayInfo {
    var id: String
    var name: String
    var frame: NSRect
    var isBuiltIn = false
}

enum DesktopCollectionsError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let value):
            return value
        }
    }
}
