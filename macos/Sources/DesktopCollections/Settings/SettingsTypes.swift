import Foundation

enum SettingsMutationError: Error, Equatable {
    case cannotRemoveLastCollection
    case invalidCollectionIndex
    case duplicateShortcut
}

enum ShortcutKind: String, Codable, CaseIterable, Hashable {
    case previous
    case next
    case show
    case restore
    case windowSwitcher

    var title: String {
        switch self {
        case .previous: "Previous collection"
        case .next: "Next collection"
        case .show: "Open the settings"
        case .restore: "Show the desktops of this collection again"
        case .windowSwitcher: "Open the switcher"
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
