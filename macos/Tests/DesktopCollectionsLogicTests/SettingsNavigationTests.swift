import Foundation

func testSettingsNavigationGroupsCoverEveryTabOnce() throws {
    let groupedTabs = SettingsTabGroup.allCases.flatMap(\.tabs)

    try expect(
        groupedTabs == SettingsTab.allCases,
        "the settings should show the most important pages first"
    )
    try expect(
        groupedTabs == [.collections, .appSwitcher, .links, .shortcuts, .settings, .statistics, .spaces],
        "activity and diagnostics should come after the pages that people need every day"
    )
    try expect(SettingsTab.settings.title == "General", "the generic Settings tab should be named General")
    try expect(
        SettingsTab.allCases.allSatisfy { !$0.helpText.isEmpty && $0.helpText != $0.title },
        "every settings category should provide descriptive hover help"
    )
}
