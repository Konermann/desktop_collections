import Foundation

enum RegisteredHotKey: UInt32 {
    case previousCollection = 1
    case nextCollection = 2
    case showWindow = 3
    case windowSwitcher = 4
    case restoreCollection = 5
}

/// The pages of the settings, the most important first.
enum SettingsTab: String, CaseIterable, Hashable {
    case collections
    case appSwitcher
    case shortcuts
    case links
    case settings
    case statistics
    case spaces

    var title: String {
        switch self {
        case .collections: "Collections"
        case .appSwitcher: "Switcher"
        case .shortcuts: "Shortcuts"
        case .links: "Links"
        case .settings: "General"
        case .statistics: "Activity"
        case .spaces: "Diagnostics"
        }
    }

    var symbolName: String {
        switch self {
        case .collections: "square.stack.3d.up"
        case .appSwitcher: "square.grid.2x2"
        case .shortcuts: "keyboard"
        case .links: "link"
        case .settings: "gearshape"
        case .statistics: "chart.bar"
        case .spaces: "stethoscope"
        }
    }

    var helpText: String {
        switch self {
        case .collections: "Your collections with their desktops, apps, browser and editor."
        case .appSwitcher: "What the switcher shows, and how it looks."
        case .shortcuts: "The keys for the switcher and your collections."
        case .links: "Which links open in the app of your collection."
        case .settings: "Start, desktops, updates and reset."
        case .statistics: "How often you open each app."
        case .spaces: "Find out why something does not work."
        }
    }
}

enum SettingsTabGroup: CaseIterable {
    case main
    case advanced

    var title: String? {
        self == .advanced ? "Advanced" : nil
    }

    var tabs: [SettingsTab] {
        switch self {
        case .main: [.collections, .appSwitcher, .shortcuts, .links, .settings]
        case .advanced: [.statistics, .spaces]
        }
    }
}

enum SpacesCommand: String, CaseIterable {
    case refresh
    case screensHaveSeparateSpaces
    case dataManagedDisplaySpaces
    case dataMissionControlAXUIElementData
    case focusedSpace
    case spacesForScreen
    case activeSpaceOnScreen
    case activeSpaces
    case allSpaces
    case spaceDisplay
    case spaceType
    case windowsForSpace
    case windowSpaces
    case moveWindowToSpace
    case toggleShowDesktop
    case toggleMissionControl
    case openMissionControl
    case closeMissionControl
    case toggleAppExpose
    case toggleLaunchPad
    case missionControlSpaceNames
    case addSpaceToScreen
    case gotoSpace
    case removeSpace
    case saveMissionControlWaitTime
    case startWatcher
    case stopWatcher

    var title: String {
        switch self {
        case .refresh: return "Refresh"
        case .screensHaveSeparateSpaces: return "Separate Spaces?"
        case .dataManagedDisplaySpaces: return "Managed Display Data"
        case .dataMissionControlAXUIElementData: return "Mission Control AX Tree"
        case .focusedSpace: return "Focused Space"
        case .spacesForScreen: return "Spaces For Screen"
        case .activeSpaceOnScreen: return "Active Space On Screen"
        case .activeSpaces: return "Active Spaces"
        case .allSpaces: return "All Spaces"
        case .spaceDisplay: return "Space Display"
        case .spaceType: return "Space Type"
        case .windowsForSpace: return "Windows For Space"
        case .windowSpaces: return "Window Spaces"
        case .moveWindowToSpace: return "Move Window To Space"
        case .toggleShowDesktop: return "Toggle Show Desktop"
        case .toggleMissionControl: return "Toggle Mission Control"
        case .openMissionControl: return "Open Mission Control"
        case .closeMissionControl: return "Close Mission Control"
        case .toggleAppExpose: return "Toggle App Expose"
        case .toggleLaunchPad: return "Toggle Launchpad"
        case .missionControlSpaceNames: return "Space Names"
        case .addSpaceToScreen: return "Add Space"
        case .gotoSpace: return "Go To Space"
        case .removeSpace: return "Remove Space"
        case .saveMissionControlWaitTime: return "Save MC Wait"
        case .startWatcher: return "Start Watcher"
        case .stopWatcher: return "Stop Watcher"
        }
    }
}
