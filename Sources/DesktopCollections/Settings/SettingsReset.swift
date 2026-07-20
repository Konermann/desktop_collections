import Foundation

enum SettingsReset {
    static func resetPreferences(_ settings: inout AppSettings) {
        settings.previousShortcut = .defaultPrevious
        settings.nextShortcut = .defaultNext
        settings.showShortcut = .defaultShow
        settings.restoreShortcut = .defaultRestore
        settings.windowSwitcherShortcut = .defaultWindowSwitcher
        settings.disabledShortcuts = nil
        settings.switcherAutoHighlight = false
        settings.switcherApplyCollectionWhileBrowsing = false
        settings.switcherHideEveryCollectionAppsInViewer = true
        settings.switcherEverywhereAppsDisplayMode = .hidden
        settings.switcherReopenRunningAppsWithoutWindows = true
        settings.switcherAdaptiveAppSizing = true
        settings.switcherFitIconSizesToAvailableSpace = true
        settings.switcherUsageIconSizeRange = .defaultUsage
        settings.switcherFitToSpaceIconSizeRange = .defaultFitToSpace
        settings.switcherConnectQuickAccessDuplicates = true
        settings.switcherSearchAllCollections = true
        settings.spacesMissionControlWaitTime = nil
        settings.linkRoutingPreferredBrowserFamily = nil
        settings.linkRoutingUseAnyAssignedBrowserFallback = true
        settings.codeLinkRoutingEnabled = true
        settings.sanitizeIncomingAppLinks = true
        settings.automaticallyManageSpacesForCollections = true
    }

    static func factorySettings(displays: [DisplayInfo]) -> AppSettings {
        var settings = AppSettings(
            selectedConfigurationID: nil,
            configurations: SettingsStore.defaultConfigurations(displays: displays)
        )
        settings.selectedConfigurationID = settings.configurations.first?.id
        SettingsStore.prepareLoadedSettings(&settings, displays: displays)
        return settings
    }
}
