import Foundation

enum RegisteredHotKey: UInt32 {
    case previousCollection = 1
    case nextCollection = 2
    case showWindow = 3
    case windowSwitcher = 4
    case restoreCollection = 5
}

enum SettingsTab: String, CaseIterable, Hashable {
    case collections
    case shortcuts
    case appSwitcher
    case links
    case statistics
    case settings
    case spaces

    var title: String {
        switch self {
        case .collections:
            return "Collections"
        case .shortcuts:
            return "Shortcuts"
        case .appSwitcher:
            return "App Switcher"
        case .links:
            return "Link Routing"
        case .statistics:
            return "Activity"
        case .settings:
            return "General"
        case .spaces:
            return "Space Diagnostics"
        }
    }

    var symbolName: String {
        switch self {
        case .collections:
            return "square.grid.2x2"
        case .shortcuts:
            return "keyboard"
        case .appSwitcher:
            return "rectangle.stack"
        case .links:
            return "link"
        case .statistics:
            return "chart.bar.xaxis"
        case .settings:
            return "gearshape"
        case .spaces:
            return "wrench.and.screwdriver"
        }
    }

    var helpText: String {
        switch self {
        case .collections:
            return "Create, rename, reorder, assign, and apply desktop collections."
        case .shortcuts:
            return "Customize global shortcuts for collections, Desktop Collections, app switching, and window actions."
        case .appSwitcher:
            return "Choose which apps appear in each collection and configure app-switching behavior."
        case .links:
            return "Route web, VS Code, and approved application links through the active desktop collection."
        case .statistics:
            return "Review app-switcher usage and manage tracked activity data."
        case .settings:
            return "Configure startup, switcher behavior, display automation, and maintenance actions."
        case .spaces:
            return "Inspect native Spaces, display mappings, windows, and advanced diagnostics."
        }
    }
}

enum SettingsTabGroup: String, CaseIterable {
    case workspace
    case preferences
    case advanced

    var title: String {
        switch self {
        case .workspace:
            return "Workspace"
        case .preferences:
            return "Preferences"
        case .advanced:
            return "Advanced"
        }
    }

    var tabs: [SettingsTab] {
        switch self {
        case .workspace:
            return [.collections, .appSwitcher, .statistics]
        case .preferences:
            return [.settings, .shortcuts, .links]
        case .advanced:
            return [.spaces]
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
    case placementLog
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
        case .placementLog: return "Placement Log"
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
