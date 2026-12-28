import Foundation

/// Something that the page "Switcher" asks. Each question has two answers.
enum SwitcherOption: CaseIterable {
    case connectsSameApp
    case fitsIcons
    case enlargesOftenUsedApps
    case searchesAllCollections
    case staysOnDesktop
    case opensMissingWindow

    /// What the option is about. The answers are pictures.
    var question: String {
        switch self {
        case .connectsSameApp: "If Quick Access has the same app"
        case .fitsIcons: "If there is room"
        case .enlargesOftenUsedApps: "If you use an app often"
        case .searchesAllCollections: "When you type"
        case .staysOnDesktop: "When you go up or down"
        case .opensMissingWindow: "If an app has no window"
        }
    }

    func answer(isOn: Bool) -> String {
        switch self {
        case .connectsSameApp: isOn ? "Line between them" : "No line"
        case .fitsIcons: isOn ? "Larger icons" : "Normal icons"
        case .enlargesOftenUsedApps: isOn ? "Larger icon" : "Same size"
        case .searchesAllCollections: isOn ? "Find all apps" : "Only this collection"
        case .staysOnDesktop: isOn ? "Desktops stay" : "Desktops follow"
        case .opensMissingWindow: isOn ? "Open one" : "Open nothing"
        }
    }

    func help(isOn: Bool) -> String {
        switch self {
        case .connectsSameApp:
            isOn ? "A line leads from Quick Access to the same app in this collection." : "Nothing connects the two."
        case .fitsIcons:
            isOn ? "Icons grow if a collection has few apps, and shrink if it has many." : "Icons always have their normal size."
        case .enlargesOftenUsedApps:
            isOn ? "Apps that you open often get larger icons, and the others smaller ones." : "All apps get icons of the same size."
        case .searchesAllCollections:
            isOn ? "Typing also finds the apps of the other collections." : "Typing leaves out the apps of the other collections."
        case .staysOnDesktop:
            isOn ? "Your desktops only change when you choose an app." : "Your desktops change together with the collection in the switcher."
        case .opensMissingWindow:
            isOn ? "A running app without a window opens a new one." : "A running app without a window only comes to the front."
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
