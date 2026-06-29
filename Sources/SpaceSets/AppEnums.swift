import Foundation

enum RegisteredHotKey: UInt32 {
    case previousCollection = 1
    case nextCollection = 2
    case showWindow = 3
    case windowSwitcher = 4
}

enum SettingsTab: String, CaseIterable {
    case collections
    case shortcuts
    case appSwitcher

    var title: String {
        switch self {
        case .collections:
            return "Collections"
        case .shortcuts:
            return "Shortcuts"
        case .appSwitcher:
            return "App Switcher"
        }
    }
}
