import AppKit
import Foundation

extension AppCoordinator {
func makeSettingsTabContent(for tab: SettingsTab) -> NSView {
    switch tab {
    case .collections:
        return makeCollectionsTab()
    case .shortcuts:
        return makeShortcutsTab()
    case .appSwitcher:
        return makeAppSwitcherTab()
    case .settings:
        return makeSettingsTab()
    case .spaces:
        return makeSpacesTab()
    }
}
}
