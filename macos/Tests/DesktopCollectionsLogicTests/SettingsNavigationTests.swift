import Foundation

func testSettingsNavigationGroupsCoverEveryTabOnce() throws {
    let groupedTabs = SettingsTabGroup.allCases.flatMap(\.tabs)

    try expect(
        groupedTabs == [.collections, .appSwitcher, .statistics, .settings, .shortcuts, .links, .spaces],
        "settings navigation should keep workspace, preferences, and advanced tools in a stable order"
    )
    try expect(
        Set(groupedTabs) == Set(SettingsTab.allCases) && groupedTabs.count == SettingsTab.allCases.count,
        "settings navigation groups should contain every tab exactly once"
    )
    try expect(SettingsTab.settings.title == "General", "the generic Settings tab should be named General")
    try expect(SettingsTab.spaces.title == "Space Diagnostics", "Spaces API tools should be presented as diagnostics")
    try expect(
        SettingsTab.allCases.allSatisfy { !$0.helpText.isEmpty && $0.helpText != $0.title },
        "every settings category should provide descriptive hover help"
    )
}
