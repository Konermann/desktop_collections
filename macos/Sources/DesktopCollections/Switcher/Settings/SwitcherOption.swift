import Foundation

/// A switch on the page "Switcher".
enum SwitcherOption: CaseIterable {
    case connectsSameApp
    case fitsIcons
    case enlargesOftenUsedApps
    case searchesAllCollections
    case staysOnDesktop
    case opensMissingWindow

    var title: String {
        switch self {
        case .connectsSameApp: "Connect the same app with a line"
        case .fitsIcons: "Fit icons to the available space"
        case .enlargesOftenUsedApps: "Larger icons for apps you use often"
        case .searchesAllCollections: "Search in all collections"
        case .staysOnDesktop: "Stay on this desktop until you choose an app"
        case .opensMissingWindow: "Open a window if an app has none"
        }
    }

    var help: String {
        switch self {
        case .connectsSameApp:
            "A line leads from the app in Quick Access to its window in this collection."
        case .fitsIcons:
            "Icons get smaller if a collection has many apps."
        case .enlargesOftenUsedApps:
            "Apps that you rarely use get smaller icons."
        case .searchesAllCollections:
            "Typing also finds the apps of the other collections."
        case .staysOnDesktop:
            "Otherwise your desktops change as soon as you go up or down in the switcher."
        case .opensMissingWindow:
            "Otherwise nothing opens if you choose a running app without a window."
        }
    }

    func isOn(in settings: AppSettings) -> Bool {
        switch self {
        case .connectsSameApp: settings.switcherConnectQuickAccessDuplicates ?? true
        case .fitsIcons: settings.switcherFitIconSizesToAvailableSpace ?? true
        case .enlargesOftenUsedApps: settings.switcherAdaptiveAppSizing ?? true
        case .searchesAllCollections: settings.switcherSearchAllCollections ?? true
        case .staysOnDesktop: !(settings.switcherApplyCollectionWhileBrowsing ?? false)
        case .opensMissingWindow: settings.switcherReopenRunningAppsWithoutWindows ?? true
        }
    }

    func set(_ isOn: Bool, in settings: inout AppSettings) {
        switch self {
        case .connectsSameApp: settings.switcherConnectQuickAccessDuplicates = isOn
        case .fitsIcons: settings.switcherFitIconSizesToAvailableSpace = isOn
        case .enlargesOftenUsedApps: settings.switcherAdaptiveAppSizing = isOn
        case .searchesAllCollections: settings.switcherSearchAllCollections = isOn
        case .staysOnDesktop: settings.switcherApplyCollectionWhileBrowsing = !isOn
        case .opensMissingWindow: settings.switcherReopenRunningAppsWithoutWindows = isOn
        }
    }
}
