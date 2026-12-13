import AppKit
import Foundation

final class CollectionsTabUIState {
    var tableView: NSTableView!
    var assignmentTitleLabel: NSTextField!
    var monitorStack: NSStackView!
    var monitorStackHeightConstraint: NSLayoutConstraint!
    var desktopFields: [String: NSTextField] = [:]
    var monitorNameFields: [String: NSTextField] = [:]
    var desktopNameFields: [String: NSTextField] = [:]
}

final class AppSwitcherSettingsUIState {
    var applyCollectionWhileBrowsingSwitch: NSSwitch!
    var everywhereAppsDisplayModePopup: NSPopUpButton!
    var reopenRunningAppsWithoutWindowsSwitch: NSSwitch!
    var adaptiveAppSizingSwitch: NSSwitch!
    var fitIconSizesToAvailableSpaceSwitch: NSSwitch!
    var iconSizingSettingsView: SwitcherIconSizingSettingsView!
    var connectQuickAccessDuplicatesSwitch: NSSwitch!
    var searchAllCollectionsSwitch: NSSwitch!
    var blocklistPopup: NSPopUpButton!
    var blocklistAddButton: NSButton!
    var blocklistStack: NSStackView!
    var assignmentCandidateGrid: SwitcherAppGridView!
    var assignmentCollectionStack: NSStackView!
    var assignmentToggleAllButton: NSButton!
    var assignmentAddHighlightedButton: NSButton!
    var assignmentClearHighlightsButton: NSButton!
    var assignmentRootStack: NSStackView!
    var assignmentRowsStack: NSStackView!
    var assignmentRowViews: [NSView] = []
    var assignmentBucketGrids: [SwitcherAppGridView] = []
    var windowPerCollectionGrid: SwitcherAppGridView!
    var allDesktopsGrid: SwitcherAppGridView!
    var configuredAppsGrid: SwitcherAppGridView!
}

final class AppUIState {
    let collections = CollectionsTabUIState()
    let appSwitcher = AppSwitcherSettingsUIState()

    var startAtLoginMenuItem: NSMenuItem!
    var startAtLoginCheckbox: NSSwitch!
    var automaticSpaceManagementSwitch: NSSwitch!
    var previousShortcutField: ShortcutField!
    var nextShortcutField: ShortcutField!
    var showShortcutField: ShortcutField!
    var restoreShortcutField: ShortcutField!
    var windowSwitcherShortcutField: ShortcutField!
    var spacesScreenPopup: NSPopUpButton!
    var spacesSpaceIDField: NSTextField!
    var spacesWindowIDField: NSComboBox!
    var spacesForceMoveCheckbox: NSSwitch!
    var spacesCloseMissionControlCheckbox: NSSwitch!
    var spacesWaitTimeField: NSTextField!
    var spacesCopyOutputButton: NSButton!
    var spacesOutputView: NSTextView!
    var spacesWatcherObserver: NSObjectProtocol?
    var spacesWatcherEvents: [String] = []
    var statusLabel: NSTextField!

    var settingsWindowDidCalculateInitialSize = false
    var isCalculatingSettingsWindowSize = false
    let settingsWindowController = DesktopCollectionsSettingsWindowController()
    var settingsWindowMouseMonitor: Any?
    var pendingSettingsScrollTabIdentifier: String?
    var pendingSettingsScrollOrigin: NSPoint?
    var pendingSettingsScrollRestorePasses = 0
}
