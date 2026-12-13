import Foundation

enum SettingsMutationError: Error, Equatable {
    case cannotRemoveLastCollection
    case invalidCollectionIndex
    case invalidCollectionKey
    case duplicateShortcut
}

enum ShortcutKind: String, Codable, CaseIterable, Hashable {
    case previous
    case next
    case show
    case restore
    case windowSwitcher

    var statusName: String {
        switch self {
        case .previous: "Previous Collection"
        case .next: "Next Collection"
        case .show: "Show Settings"
        case .restore: "Restore Desktops"
        case .windowSwitcher: "App Switcher"
        }
    }
}

struct SwitcherAppRemovalResult: Equatable {
    var collectionAssignments = 0
    var windowPolicies = 0
    var allDesktopsPolicies = 0
    var hiddenEntries = 0
    var displayNames = 0
    var browserOverrides = 0
    var codeEditorOverrides = 0
    var appLinkTargets = 0

    var removedReferenceCount: Int {
        collectionAssignments + windowPolicies + allDesktopsPolicies + hiddenEntries + displayNames +
            browserOverrides + codeEditorOverrides + appLinkTargets
    }
}
