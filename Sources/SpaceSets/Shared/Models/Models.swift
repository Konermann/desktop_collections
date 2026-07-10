import AppKit
import Carbon
import Foundation

struct DesktopConfiguration: Codable, Equatable {
    var id: UUID
    var name: String
    var assignments: [String: Int]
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
    static let legacyWindowSwitcher = KeyboardShortcut(
        keyCode: 48,
        modifierRawValue: shortcutModifiers([.command, .option]).rawValue,
        keyName: "Tab"
    )
    static let defaultNativeCommandTab = KeyboardShortcut(
        keyCode: 48,
        modifierRawValue: shortcutModifiers([.command]).rawValue,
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
        return event.keyCode == keyCode && modifiers.rawValue == modifierRawValue
    }

    private static let shortcutModifiersMask = shortcutModifiers([.control, .option, .shift, .command])

    private static func shortcutModifiers(_ flags: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        flags.intersection(.deviceIndependentFlagsMask)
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
        50: "`",
        53: "Esc",
        123: "Left",
        124: "Right",
        125: "Down",
        126: "Up"
    ]
}

struct AppSettings: Codable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var selectedConfigurationID: UUID?
    var configurations: [DesktopConfiguration]
    var previousShortcut: KeyboardShortcut? = nil
    var nextShortcut: KeyboardShortcut? = nil
    var showShortcut: KeyboardShortcut? = nil
    var restoreShortcut: KeyboardShortcut? = nil
    var windowSwitcherShortcut: KeyboardShortcut? = nil
    var nativeCommandTabShortcut: KeyboardShortcut? = nil
    var switcherBlocklist: [SwitcherBlockedApp]? = nil
    var switcherCollectionApps: [String: [SwitcherKnownApp]]? = nil
    var switcherCollectionAppsAreManual: Bool? = nil
    var switcherAutoHighlight: Bool? = nil
    var switcherApplyCollectionWhileBrowsing: Bool? = nil
    var switcherHideEveryCollectionAppsInViewer: Bool? = nil
    var switcherEverywhereAppsDisplayMode: SwitcherEverywhereAppsDisplayMode? = nil
    var switcherReopenRunningAppsWithoutWindows: Bool? = nil
    var spacesMissionControlWaitTime: Double? = nil

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        selectedConfigurationID: UUID?,
        configurations: [DesktopConfiguration],
        previousShortcut: KeyboardShortcut? = nil,
        nextShortcut: KeyboardShortcut? = nil,
        showShortcut: KeyboardShortcut? = nil,
        restoreShortcut: KeyboardShortcut? = nil,
        windowSwitcherShortcut: KeyboardShortcut? = nil,
        nativeCommandTabShortcut: KeyboardShortcut? = nil,
        switcherBlocklist: [SwitcherBlockedApp]? = nil,
        switcherCollectionApps: [String: [SwitcherKnownApp]]? = nil,
        switcherCollectionAppsAreManual: Bool? = nil,
        switcherAutoHighlight: Bool? = nil,
        switcherApplyCollectionWhileBrowsing: Bool? = nil,
        switcherHideEveryCollectionAppsInViewer: Bool? = nil,
        switcherEverywhereAppsDisplayMode: SwitcherEverywhereAppsDisplayMode? = nil,
        switcherReopenRunningAppsWithoutWindows: Bool? = nil,
        spacesMissionControlWaitTime: Double? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.selectedConfigurationID = selectedConfigurationID
        self.configurations = configurations
        self.previousShortcut = previousShortcut
        self.nextShortcut = nextShortcut
        self.showShortcut = showShortcut
        self.restoreShortcut = restoreShortcut
        self.windowSwitcherShortcut = windowSwitcherShortcut
        self.nativeCommandTabShortcut = nativeCommandTabShortcut
        self.switcherBlocklist = switcherBlocklist
        self.switcherCollectionApps = switcherCollectionApps
        self.switcherCollectionAppsAreManual = switcherCollectionAppsAreManual
        self.switcherAutoHighlight = switcherAutoHighlight
        self.switcherApplyCollectionWhileBrowsing = switcherApplyCollectionWhileBrowsing
        self.switcherHideEveryCollectionAppsInViewer = switcherHideEveryCollectionAppsInViewer
        self.switcherEverywhereAppsDisplayMode = switcherEverywhereAppsDisplayMode
        self.switcherReopenRunningAppsWithoutWindows = switcherReopenRunningAppsWithoutWindows
        self.spacesMissionControlWaitTime = spacesMissionControlWaitTime
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case selectedConfigurationID
        case configurations
        case previousShortcut
        case nextShortcut
        case showShortcut
        case restoreShortcut
        case windowSwitcherShortcut
        case nativeCommandTabShortcut
        case switcherBlocklist
        case switcherCollectionApps
        case switcherCollectionAppsAreManual
        case switcherAutoHighlight
        case switcherApplyCollectionWhileBrowsing
        case switcherHideEveryCollectionAppsInViewer
        case switcherEverywhereAppsDisplayMode
        case switcherReopenRunningAppsWithoutWindows
        case spacesMissionControlWaitTime
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 0
        selectedConfigurationID = try container.decodeIfPresent(UUID.self, forKey: .selectedConfigurationID)
        configurations = try container.decode([DesktopConfiguration].self, forKey: .configurations)
        previousShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .previousShortcut)
        nextShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .nextShortcut)
        showShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .showShortcut)
        restoreShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .restoreShortcut)
        windowSwitcherShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .windowSwitcherShortcut)
        nativeCommandTabShortcut = try container.decodeIfPresent(KeyboardShortcut.self, forKey: .nativeCommandTabShortcut)
        switcherBlocklist = try container.decodeIfPresent([SwitcherBlockedApp].self, forKey: .switcherBlocklist)
        switcherCollectionApps = try container.decodeIfPresent([String: [SwitcherKnownApp]].self, forKey: .switcherCollectionApps)
        switcherCollectionAppsAreManual = try container.decodeIfPresent(Bool.self, forKey: .switcherCollectionAppsAreManual)
        switcherAutoHighlight = try container.decodeIfPresent(Bool.self, forKey: .switcherAutoHighlight)
        switcherApplyCollectionWhileBrowsing = try container.decodeIfPresent(Bool.self, forKey: .switcherApplyCollectionWhileBrowsing)
        switcherHideEveryCollectionAppsInViewer = try container.decodeIfPresent(Bool.self, forKey: .switcherHideEveryCollectionAppsInViewer)
        switcherEverywhereAppsDisplayMode = try container.decodeIfPresent(SwitcherEverywhereAppsDisplayMode.self, forKey: .switcherEverywhereAppsDisplayMode)
        switcherReopenRunningAppsWithoutWindows = try container.decodeIfPresent(Bool.self, forKey: .switcherReopenRunningAppsWithoutWindows)
        spacesMissionControlWaitTime = try container.decodeIfPresent(Double.self, forKey: .spacesMissionControlWaitTime)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encodeIfPresent(selectedConfigurationID, forKey: .selectedConfigurationID)
        try container.encode(configurations, forKey: .configurations)
        try container.encodeIfPresent(previousShortcut, forKey: .previousShortcut)
        try container.encodeIfPresent(nextShortcut, forKey: .nextShortcut)
        try container.encodeIfPresent(showShortcut, forKey: .showShortcut)
        try container.encodeIfPresent(restoreShortcut, forKey: .restoreShortcut)
        try container.encodeIfPresent(windowSwitcherShortcut, forKey: .windowSwitcherShortcut)
        try container.encodeIfPresent(nativeCommandTabShortcut, forKey: .nativeCommandTabShortcut)
        try container.encodeIfPresent(switcherBlocklist, forKey: .switcherBlocklist)
        try container.encodeIfPresent(switcherCollectionApps, forKey: .switcherCollectionApps)
        try container.encodeIfPresent(switcherCollectionAppsAreManual, forKey: .switcherCollectionAppsAreManual)
        try container.encodeIfPresent(switcherAutoHighlight, forKey: .switcherAutoHighlight)
        try container.encodeIfPresent(switcherApplyCollectionWhileBrowsing, forKey: .switcherApplyCollectionWhileBrowsing)
        try container.encodeIfPresent(switcherHideEveryCollectionAppsInViewer, forKey: .switcherHideEveryCollectionAppsInViewer)
        try container.encodeIfPresent(switcherEverywhereAppsDisplayMode, forKey: .switcherEverywhereAppsDisplayMode)
        try container.encodeIfPresent(switcherReopenRunningAppsWithoutWindows, forKey: .switcherReopenRunningAppsWithoutWindows)
        try container.encodeIfPresent(spacesMissionControlWaitTime, forKey: .spacesMissionControlWaitTime)
    }
}

enum SwitcherEverywhereAppsDisplayMode: String, Codable, CaseIterable {
    case hidden
    case mergedIntoCollections
    case separateTopRow

    var title: String {
        switch self {
        case .hidden:
            return "Hide in App Viewer"
        case .mergedIntoCollections:
            return "Show in Every Collection"
        case .separateTopRow:
            return "Show as Top Row"
        }
    }

    var statusText: String {
        switch self {
        case .hidden:
            return "Every Collection apps are hidden in the app viewer."
        case .mergedIntoCollections:
            return "Every Collection apps are shown inside each collection row."
        case .separateTopRow:
            return "Every Collection apps are shown as a separate top row."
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
    var unexpectedTargetLabels: [String] = []

    var isRunning: Bool {
        application != nil
    }

    var dedupeKey: String {
        if let application {
            return "pid:\(application.processIdentifier)"
        }
        return "id:\(id)"
    }
}

enum SwitcherItemCollectionRole: Equatable {
    case assigned
    case unexpectedlyPresent
}

struct SwitcherCollectionRow {
    var configurationIndex: Int
    var configuration: DesktopConfiguration
    var items: [SwitcherItem]
    var isEverywhereRow: Bool = false
}

struct DisplayInfo {
    var id: String
    var name: String
    var frame: NSRect
}

enum SpaceSetsError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let value):
            return value
        }
    }
}
