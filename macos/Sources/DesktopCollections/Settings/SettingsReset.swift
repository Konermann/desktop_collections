import Foundation

enum SettingsReset {
    static func resetPreferences(_ settings: inout AppSettings) {
        settings.previousShortcut = .defaultPrevious
        settings.nextShortcut = .defaultNext
        settings.showShortcut = .defaultShow
        settings.restoreShortcut = .defaultRestore
        settings.windowSwitcherShortcut = .defaultWindowSwitcher
        settings.disabledShortcuts = nil
        settings.switcherApplyCollectionWhileBrowsing = false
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
        settings.sanitizeIncomingAppLinks = true
        settings.automaticallyManageSpacesForCollections = nil
        settings.automaticUpdatesEnabled = nil
    }

    /// The welcome window asks for every permission again, so nothing is counted until then.
    static func factorySettings(
        displays: [DisplayInfo],
        desktops: DesktopNumbers = [:],
        replacing previous: AppSettings? = nil
    ) -> AppSettings {
        var settings = AppSettings(
            selectedConfigurationID: nil,
            configurations: SettingsStore.defaultConfigurations(displays: displays, desktops: desktops)
        )
        settings.selectedConfigurationID = settings.configurations.first?.id
        settings.switcherUsageTrackingEnabled = false
        // macOS may still send links here. These are the way back to the previous browser and editor.
        settings.linkRoutingFallbackBrowser = previous?.linkRoutingFallbackBrowser
        settings.codeLinkRoutingFallbackEditor = previous?.codeLinkRoutingFallbackEditor
        settings.codeLinkRoutingPreviousEditors = previous?.codeLinkRoutingPreviousEditors
        SettingsStore.prepareLoadedSettings(&settings, displays: displays, desktops: desktops)
        return settings
    }
}
