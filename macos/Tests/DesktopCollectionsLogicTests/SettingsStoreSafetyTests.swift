import Foundation

func testInvalidSettingsArePreserved() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsSettingsTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let settingsURL = root.appendingPathComponent("settings.json")
    let invalidData = Data("{ definitely-not-json".utf8)
    try SecureLocalStorage.write(invalidData, to: settingsURL)

    let settings = SettingsStore(url: settingsURL).load(displays: [display("m1")])
    let recoveryURL = root.appendingPathComponent("settings.invalid.json")
    let recoveredData = try Data(contentsOf: recoveryURL)
    let recoveryAttributes = try FileManager.default.attributesOfItem(atPath: recoveryURL.path)
    let recoveryMode = (recoveryAttributes[.posixPermissions] as? NSNumber)?.intValue ?? 0

    try expect(!settings.configurations.isEmpty, "invalid settings should fall back to defaults")
    try expect(recoveredData == invalidData, "invalid settings should be preserved for recovery")
    try expect(recoveryMode & 0o777 == 0o600, "recovered settings should remain private")
}

func testOversizedSettingsRecoveryIsLosslessAndWritesStayBounded() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsSettingsTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let settingsURL = root.appendingPathComponent("settings.json")
    let oversizedData = Data(repeating: 65, count: Int(SettingsStore.maximumFileBytes) + 1)
    try SecureLocalStorage.write(oversizedData, to: settingsURL)

    let store = SettingsStore(url: settingsURL)
    let settings = store.load(displays: [display("m1")])
    let recoveryData = try Data(contentsOf: root.appendingPathComponent("settings.invalid.json"))

    try expect(!settings.configurations.isEmpty, "oversized settings should safely fall back to defaults")
    try expect(
        recoveryData == oversizedData,
        "oversized settings recovery should preserve the complete original without loading it into memory"
    )
    try expect(store.save(settings), "valid fallback settings should remain writable")
    let validData = try Data(contentsOf: settingsURL)
    var oversizedSettings = settings
    oversizedSettings.configurations[0].name = String(
        repeating: "x",
        count: Int(SettingsStore.maximumFileBytes) + 1
    )
    try expect(!store.save(oversizedSettings), "app-generated settings beyond the read limit should be rejected")
    let retainedValidData = try Data(contentsOf: settingsURL)
    try expect(
        retainedValidData == validData,
        "rejecting an oversized save should leave the previous valid settings file intact"
    )
}

func testSettingsStoreScheduledSaveCoalescesAndClearsLoadError() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsSettingsTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let settingsURL = root.appendingPathComponent("settings.json")
    let corruptData = Data("{ broken".utf8)
    try SecureLocalStorage.write(corruptData, to: settingsURL)

    let store = SettingsStore(url: settingsURL)
    var loaded = store.load(displays: [display("m1")])
    try expect(
        store.loadProblem != nil,
        "corrupt settings should record a load error description"
    )
    let untouchedData = try Data(contentsOf: settingsURL)
    try expect(
        untouchedData == corruptData,
        "loading corrupt settings should not overwrite the original file before an explicit save"
    )

    var first = loaded
    first.configurations[0].name = "First"
    var second = loaded
    second.configurations[0].name = "Second"

    store.scheduleSave(first, delay: 0.25)
    store.scheduleSave(second, delay: 0.25)
    try expect(store.flush(), "flushing coalesced scheduled saves should succeed")
    try expect(
        store.loadProblem == nil,
        "a successful flushed save should clear the prior load error description"
    )

    let reloadedAfterFlush = SettingsStore(url: settingsURL).load(displays: [display("m1")])
    try expect(
        reloadedAfterFlush.configurations[0].name == "Second",
        "coalesced flush should persist the latest scheduled snapshot"
    )

    loaded.configurations[0].name = "Third"
    let semaphore = DispatchSemaphore(value: 0)
    var asyncSucceeded = false
    store.scheduleSave(loaded, delay: 0.02) { succeeded in
        asyncSucceeded = succeeded
        semaphore.signal()
    }
    try expect(
        semaphore.wait(timeout: .now() + 2.0) == .success,
        "scheduled debounced save should complete asynchronously"
    )
    try expect(asyncSucceeded, "scheduled debounced save should succeed")

    let reloadedAfterAsync = SettingsStore(url: settingsURL).load(displays: [display("m1")])
    try expect(
        reloadedAfterAsync.configurations[0].name == "Third",
        "asynchronous debounced save should write the latest settings to disk"
    )
}

func testDamagedSettingsWithoutBackupAreNeverReplaced() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsSettingsTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    // A folder that is not empty stands in the way of the backup.
    let settingsURL = root.appendingPathComponent("settings.json")
    let damagedData = Data("{ my collections".utf8)
    try SecureLocalStorage.write(damagedData, to: settingsURL)
    try SecureLocalStorage.prepareDirectory(root.appendingPathComponent("settings.invalid.json/locked"))
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o500],
        ofItemAtPath: root.appendingPathComponent("settings.invalid.json").path
    )

    let store = SettingsStore(url: settingsURL)
    let defaults = store.load(displays: [display("m1")])
    try expect(store.loadProblem?.contains("not saved") == true, "the user should learn that nothing is saved")
    try expect(!store.save(defaults), "defaults must not replace the only copy of the user's settings")
    let currentData = try Data(contentsOf: settingsURL)
    try expect(currentData == damagedData, "the damaged file should be untouched")

    try FileManager.default.removeItem(at: settingsURL)
    try expect(store.save(defaults), "saving should work again once the damaged file is gone")
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o700],
        ofItemAtPath: root.appendingPathComponent("settings.invalid.json").path
    )
}

func testUnknownChoicesFromNewerVersionsKeepTheCollections() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsSettingsTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let id = UUID().uuidString
    let settingsURL = root.appendingPathComponent("settings.json")
    try SecureLocalStorage.write(Data("""
    {
      "configurations": [
        {"id": "\(id)", "name": "Work", "assignments": {"m1": 1}},
        {"id": "\(id)", "name": "Copy", "assignments": {"m1": 2}}
      ],
      "switcherEverywhereAppsDisplayMode": "floatingFromTheFuture",
      "disabledShortcuts": ["show", "teleport"]
    }
    """.utf8), to: settingsURL)

    let store = SettingsStore(url: settingsURL)
    let settings = store.load(displays: [display("m1")])
    try expect(store.loadProblem == nil, "an unknown choice should not make the file unreadable")
    try expect(settings.configurations.map(\.name) == ["Work", "Copy"], "all collections should survive")
    try expect(settings.switcherEverywhereAppsDisplayMode == nil, "an unknown display mode should fall back to the default")
    try expect(settings.disabledShortcuts == [.show], "known entries next to an unknown one should survive")
    try expect(
        Set(settings.configurations.map(\.id)).count == 2 && settings.configurations[0].id.uuidString == id,
        "a repeated collection ID should be replaced, because lookups by ID would crash"
    )
}

func testNewUsersStartWithSomeApps() throws {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsSettingsTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("settings.json")

    let first = SettingsStore(url: url).load(displays: [display("m1")])
    let quickAccess = first.switcherCollectionApps?[AppCoordinator.switcherQuickAccessKey] ?? []
    try expect(quickAccess.map(\.id) == ["/System/Library/CoreServices/Finder.app"], "Finder belongs everywhere, got \(quickAccess)")
    try expect(first.switcherEverywhereAppsDisplayMode == .separateTopRow, "Quick Access should be visible")
    let searchOnly = first.switcherCollectionApps?[AppCoordinator.switcherSearchOnlyKey] ?? []
    try expect(
        searchOnly.count == 4 && searchOnly.allSatisfy { FileManager.default.fileExists(atPath: $0.id) && !$0.name.hasSuffix(".app") },
        "small tools of macOS should only be in search, got \(searchOnly)"
    )

    let app = testApp
    app.settings = first
    let own = "io.github.konermann.desktopcollections"
    runningTestApps = [
        TestApplication(path: "/Elsewhere/Desktop Collections.app", processIdentifier: 900_010, bundleIdentifier: own),
        TestApplication(path: "/Elsewhere/Editor.app", processIdentifier: 900_011)
    ]
    app.appSettingsController.reload()
    defer {
        runningTestApps = []
        app.settings = AppSettings(selectedConfigurationID: nil, configurations: [])
        app.appSettingsController.reload()
    }
    let running = app.appSettingsController.appsWithoutPlace().map(\.name)
    try expect(running == ["Editor"], "Desktop Collections should be hidden wherever it is, got \(running)")

    let collection = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["m1": 1])
    let old = AppSettings(selectedConfigurationID: collection.id, configurations: [collection])
    try SecureLocalStorage.write(try JSONEncoder().encode(old), to: url)
    let known = SettingsStore(url: url).load(displays: [display("m1")])
    try expect(
        known.switcherCollectionApps == nil && known.switcherBlocklist == nil && known.switcherEverywhereAppsDisplayMode == nil,
        "an update must not move any app"
    )
}

func testSettingsResetLevelsPreserveTheExpectedData() throws {
    let configurationID = UUID()
    let configuredApp = known("com.example.code", "Code")
    var settings = AppSettings(
        selectedConfigurationID: configurationID,
        configurations: [
            DesktopConfiguration(id: configurationID, name: "Work", assignments: ["m1": 7])
        ]
    )
    settings.switcherCollectionApps = ["collection": [configuredApp]]
    settings.switcherAppDisplayNames = [configuredApp.id: "Editor"]
    settings.switcherApplyCollectionWhileBrowsing = true
    settings.switcherSearchAllCollections = false
    settings.switcherAdaptiveAppSizing = false
    settings.switcherFitIconSizesToAvailableSpace = false
    settings.switcherUsageIconSizeRange = SwitcherIconSizeRange(minimum: 0.85, maximum: 1.10)
    settings.switcherFitToSpaceIconSizeRange = SwitcherIconSizeRange(minimum: 0.75, maximum: 2.50)
    settings.switcherUsageTrackingEnabled = false
    settings.disabledShortcuts = [.show, .windowSwitcher]
    settings.automaticallyManageSpacesForCollections = true
    settings.codeLinkRoutingEnabled = false
    settings.sanitizeIncomingAppLinks = false
    settings.onboardingVersion = OnboardingPolicy.currentVersion
    settings.previousShortcut = KeyboardShortcut(keyCode: 0, modifierRawValue: 0, keyName: "A")

    SettingsReset.resetPreferences(&settings)

    try expect(settings.configurations[0].name == "Work", "settings reset should preserve collections")
    try expect(settings.switcherCollectionApps?["collection"] == [configuredApp], "settings reset should preserve configured apps")
    try expect(settings.switcherAppDisplayNames?[configuredApp.id] == "Editor", "settings reset should preserve app aliases")
    try expect(settings.switcherApplyCollectionWhileBrowsing == false, "settings reset should defer collection changes")
    try expect(settings.switcherEverywhereAppsDisplayMode == .separateTopRow, "settings reset should show Quick Access")
    try expect(settings.switcherSearchAllCollections == true, "settings reset should restore global search")
    try expect(settings.switcherAdaptiveAppSizing == true, "settings reset should restore adaptive sizing")
    try expect(settings.switcherFitIconSizesToAvailableSpace == true, "settings reset should restore screen-fit icon sizing")
    try expect(settings.switcherUsageIconSizeRange == .defaultUsage, "settings reset should restore the default usage icon range")
    try expect(settings.switcherFitToSpaceIconSizeRange == .defaultFitToSpace, "settings reset should restore fit-to-space sizing")
    try expect(settings.switcherUsageTrackingEnabled == false, "settings reset should preserve the usage privacy choice")
    try expect(settings.automaticallyManageSpacesForCollections == nil, "settings reset should ask about desktops again")
    try expect(settings.codeLinkRoutingEnabled == false, "settings reset should keep a declined VS Code link routing")
    try expect(settings.sanitizeIncomingAppLinks == true, "settings reset should restore app-link sanitization")
    try expect(
        settings.onboardingVersion == OnboardingPolicy.currentVersion,
        "settings reset should preserve completed consent"
    )
    try expect(settings.previousShortcut == .defaultPrevious, "settings reset should restore default shortcuts")
    try expect(settings.disabledShortcuts == nil, "settings reset should re-enable default shortcuts")

    let previousBrowser = LinkBrowserReference(id: "org.mozilla.firefox", name: "Firefox", bundlePath: nil)
    settings.linkRoutingFallbackBrowser = previousBrowser
    for scheme in CodeEditorURLScheme.supportedSchemes {
        settings.setPreviousEditor(RoutedApplicationReference(id: scheme, name: scheme, bundlePath: nil), for: scheme)
    }
    settings.switcherUsageTrackingEnabled = true
    let factorySettings = SettingsReset.factorySettings(displays: [display("m1")], replacing: settings)
    try expect(factorySettings.linkRoutingFallbackBrowser == previousBrowser, "factory reset should keep the way back to the previous browser")
    try expect(factorySettings.previousEditors == settings.previousEditors, "factory reset should keep the way back to the previous editors")
    try expect(factorySettings.switcherUsageTrackingEnabled == false, "factory reset should not count anything before asking again")
    try expect(factorySettings.configurations.count == 9, "factory reset should rebuild default collections")
    try expect(factorySettings.switcherCollectionApps?["collection"] == nil, "factory reset should remove configured apps")
    try expect(factorySettings.switcherAppDisplayNames == nil, "factory reset should remove app aliases")
    try expect(factorySettings.switcherSearchAllCollections == true, "factory reset should use global search by default")
    try expect(factorySettings.automaticallyManageSpacesForCollections == nil, "factory reset should ask about desktops again")
    try expect(factorySettings.codeLinkRoutingEnabled == true, "factory reset should enable VS Code link routing")
    try expect(factorySettings.onboardingVersion == nil, "factory reset should clear completed consent")
}
