import AppKit
import Foundation

func testSecureLocalStoragePermissionsAndBounds() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsStorageTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let url = root.appendingPathComponent("diagnostics/debug.log")
    try SecureLocalStorage.write(Data("initial".utf8), to: url)
    try SecureLocalStorage.append(Data(repeating: 65, count: 96), to: url, maximumBytes: 64)

    let directoryAttributes = try FileManager.default.attributesOfItem(atPath: url.deletingLastPathComponent().path)
    let fileAttributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let directoryMode = (directoryAttributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
    let fileMode = (fileAttributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
    let fileSize = (fileAttributes[.size] as? NSNumber)?.intValue ?? 0

    try expect(directoryMode & 0o777 == 0o700, "private storage directories should use mode 0700")
    try expect(fileMode & 0o777 == 0o600, "private storage files should use mode 0600")
    try expect(fileSize == 64, "bounded append should not exceed its byte limit")
}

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

func testDefaultDesktopAssignments() throws {
    let displays = [display("m1"), display("m2"), display("m3")]
    let configurations = SettingsStore.defaultConfigurations(displays: displays)
    try expect(configurations.count == 3, "three displays should default to three collections")
    try expect(configurations[0].assignments == ["m1": 1, "m2": 4, "m3": 7], "collection 1 should map to 1+4+7")
    try expect(configurations[1].assignments == ["m1": 2, "m2": 5, "m3": 8], "collection 2 should map to 2+5+8")
    try expect(configurations[2].assignments == ["m1": 3, "m2": 6, "m3": 9], "collection 3 should map to 3+6+9")
}

func testDesktopShortcutDescriptors() throws {
    let desktop1 = try requireShortcut(1)
    let desktop10 = try requireShortcut(10)
    let desktop11 = try requireShortcut(11)
    let desktop20 = try requireShortcut(20)

    try expect(desktop1.keyCode == 18 && !desktop1.usesOption, "desktop 1 should use Control+1")
    try expect(desktop10.keyCode == 29 && !desktop10.usesOption, "desktop 10 should use Control+0")
    try expect(desktop11.keyCode == 18 && desktop11.usesOption, "desktop 11 should use Control+Option+1")
    try expect(desktop20.keyCode == 29 && desktop20.usesOption, "desktop 20 should use Control+Option+0")
    try expect(SpaceSwitcher.desktopShortcutDescriptor(forDesktopNumber: 0) == nil, "desktop 0 should not be supported")
    try expect(SpaceSwitcher.desktopShortcutDescriptor(forDesktopNumber: 21) == nil, "desktop 21 should not be supported")

    let displays = [display("1"), display("2"), display("3")]
    let work = DesktopConfiguration(
        id: UUID(),
        name: "Work",
        assignments: ["1": 2, "2": 7, "3": 12]
    )
    let batches = try SpaceSwitcher.modifierSeparatedDisplayBatches(
        configuration: work,
        displays: displays
    )
    try expect(
        batches.map { batch in batch.map { $0.id } } == [["1", "2"], ["3"]],
        "Control and Control+Option desktops should be dispatched as separate batches"
    )
}

func requireShortcut(_ desktopNumber: Int) throws -> (keyCode: CGKeyCode, usesOption: Bool) {
    guard let descriptor = SpaceSwitcher.desktopShortcutDescriptor(forDesktopNumber: desktopNumber) else {
        throw TestFailure(description: "missing shortcut for desktop \(desktopNumber)")
    }
    return descriptor
}

func testSettingsDefaultsAreBackfilled() throws {
    let configurationID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    let json = """
    {
      "selectedConfigurationID": "\(configurationID.uuidString)",
      "disabledShortcuts": ["show"],
      "configurations": [
        {
          "id": "\(configurationID.uuidString)",
          "name": "Personal",
          "assignments": {
            "m1": 1
          }
        }
      ]
    }
    """
    var settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))

    SettingsStore.prepareLoadedSettings(&settings, displays: [display("m1"), display("m2")])

    try expect(settings.windowSwitcherShortcut == .defaultWindowSwitcher, "legacy window switcher shortcut should default to Option+Tab")
    try expect(settings.restoreShortcut == .defaultRestore, "restore shortcut should be backfilled")
    try expect(settings.disabledShortcuts == [.show], "explicitly disabled shortcuts should survive default backfilling")
    try expect(settings.configurations[0].assignments["m2"] == 5, "normalization should add missing display assignments")
    try expect(settings.configurations[0].preferredBrowser == nil, "legacy collections should decode with automatic browser selection")
    try expect(settings.linkRoutingUseAnyAssignedBrowserFallback == true, "legacy settings should use assigned browser fallback by default")
    try expect(settings.automaticallyManageSpacesForCollections == true, "automatic Space management should be on by default")
    try expect(settings.switcherConnectQuickAccessDuplicates == true, "Quick Access duplicate connections should be on by default")
    try expect(settings.switcherFitIconSizesToAvailableSpace == true, "switcher screen-fit icon sizing should be on by default")
    try expect(settings.switcherUsageIconSizeRange == .defaultUsage, "usage icon sizing should use the default range")
    try expect(settings.switcherFitToSpaceIconSizeRange == .defaultFitToSpace, "fit-to-space sizing should use the default range")
    try expect(settings.switcherUsageTrackingEnabled == true, "legacy adaptive sizing should keep local usage tracking enabled")
    try expect(settings.switcherSearchAllCollections == true, "switcher search should include every collection by default")

    settings.automaticallyManageSpacesForCollections = false
    SettingsStore.prepareLoadedSettings(&settings, displays: [display("m1"), display("m2")])
    try expect(settings.automaticallyManageSpacesForCollections == false, "an explicit manual Space choice should be preserved")
}

func testSettingsLegacyProductIdentifiersAreMigrated() throws {
    let configuration = DesktopConfiguration(id: UUID(), name: "Default", assignments: [:])
    let legacyRuntimeID = "__spacesets_runtime_pid__:42:org.mozilla.firefox"
    var settings = AppSettings(
        selectedConfigurationID: configuration.id,
        configurations: [configuration]
    )
    settings.switcherCollectionApps = [
        "__spacesets_every_collection__": [SwitcherKnownApp(id: legacyRuntimeID, name: "Firefox")]
    ]
    settings.switcherWindowPerCollectionApps = [
        SwitcherKnownApp(id: legacyRuntimeID, name: "Firefox")
    ]
    settings.switcherAppDisplayNames = [legacyRuntimeID: "Firefox Work"]
    settings.linkRoutingFallbackBrowser = LinkBrowserReference(
        id: "local.spacesets.app",
        name: "SpaceSets",
        bundlePath: "/Applications/SpaceSets.app"
    )

    SettingsStore.prepareLoadedSettings(&settings, displays: [])
    let currentRuntimeID = "__desktopcollections_runtime_pid__:42:org.mozilla.firefox"

    try expect(
        settings.switcherCollectionApps?["__desktopcollections_every_collection__"]?.first?.id == currentRuntimeID,
        "Quick Access and stored runtime identifiers should migrate to the renamed product keys"
    )
    try expect(
        settings.switcherWindowPerCollectionApps?.first?.id == currentRuntimeID,
        "window-per-collection identifiers should migrate"
    )
    try expect(
        settings.switcherAppDisplayNames?[currentRuntimeID] == "Firefox Work",
        "display-name keys should migrate"
    )
    try expect(
        settings.linkRoutingFallbackBrowser == nil,
        "the retired app should not remain configured as its own fallback browser"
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
    settings.switcherAutoHighlight = true
    settings.switcherApplyCollectionWhileBrowsing = true
    settings.switcherSearchAllCollections = false
    settings.switcherAdaptiveAppSizing = false
    settings.switcherFitIconSizesToAvailableSpace = false
    settings.switcherUsageIconSizeRange = SwitcherIconSizeRange(minimum: 0.85, maximum: 1.10)
    settings.switcherFitToSpaceIconSizeRange = SwitcherIconSizeRange(minimum: 0.75, maximum: 2.50)
    settings.switcherUsageTrackingEnabled = false
    settings.disabledShortcuts = [.show, .windowSwitcher]
    settings.automaticallyManageSpacesForCollections = true
    settings.previousShortcut = KeyboardShortcut(keyCode: 0, modifierRawValue: 0, keyName: "A")

    SettingsReset.resetPreferences(&settings)

    try expect(settings.configurations[0].name == "Work", "settings reset should preserve collections")
    try expect(settings.switcherCollectionApps?["collection"] == [configuredApp], "settings reset should preserve configured apps")
    try expect(settings.switcherAppDisplayNames?[configuredApp.id] == "Editor", "settings reset should preserve app aliases")
    try expect(settings.switcherAutoHighlight == false, "settings reset should restore manual highlighting")
    try expect(settings.switcherApplyCollectionWhileBrowsing == false, "settings reset should defer collection changes")
    try expect(settings.switcherSearchAllCollections == true, "settings reset should restore global search")
    try expect(settings.switcherAdaptiveAppSizing == true, "settings reset should restore adaptive sizing")
    try expect(settings.switcherFitIconSizesToAvailableSpace == true, "settings reset should restore screen-fit icon sizing")
    try expect(settings.switcherUsageIconSizeRange == .defaultUsage, "settings reset should restore the default usage icon range")
    try expect(settings.switcherFitToSpaceIconSizeRange == .defaultFitToSpace, "settings reset should restore fit-to-space sizing")
    try expect(settings.switcherUsageTrackingEnabled == false, "settings reset should preserve the usage privacy choice")
    try expect(settings.automaticallyManageSpacesForCollections == true, "settings reset should restore automatic Space management")
    try expect(settings.previousShortcut == .defaultPrevious, "settings reset should restore default shortcuts")
    try expect(settings.disabledShortcuts == nil, "settings reset should re-enable default shortcuts")

    let factorySettings = SettingsReset.factorySettings(displays: [display("m1")])
    try expect(factorySettings.configurations.count == 9, "factory reset should rebuild default collections")
    try expect(factorySettings.switcherCollectionApps == nil, "factory reset should remove configured apps")
    try expect(factorySettings.switcherAppDisplayNames == nil, "factory reset should remove app aliases")
    try expect(factorySettings.switcherSearchAllCollections == true, "factory reset should use global search by default")
    try expect(factorySettings.automaticallyManageSpacesForCollections == true, "factory reset should enable automatic Space management")
}

func testSettingsResetDesktopAssignments() throws {
    let displays = [display("m1"), display("m2"), display("m3")]
    var settings = AppSettings(
        selectedConfigurationID: nil,
        configurations: (0..<4).map { index in
            DesktopConfiguration(
                id: UUID(),
                name: "Collection \(index + 1)",
                assignments: ["stale": 99]
            )
        }
    )

    let collectionCount = SettingsService.resetDesktopAssignments(&settings, displays: displays)

    try expect(collectionCount == 4, "reset should use the current collection count")
    try expect(settings.configurations[0].assignments == ["m1": 1, "m2": 5, "m3": 9], "collection 1 should own first desktop of each display group")
    try expect(settings.configurations[1].assignments == ["m1": 2, "m2": 6, "m3": 10], "collection 2 should own second desktop of each display group")
    try expect(settings.configurations[2].assignments == ["m1": 3, "m2": 7, "m3": 11], "collection 3 should own third desktop of each display group")
    try expect(settings.configurations[3].assignments == ["m1": 4, "m2": 8, "m3": 12], "collection 4 should own fourth desktop of each display group")
}

func testSettingsAddMissingDisplayAssignments() throws {
    let firstID = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!
    let secondID = UUID(uuidString: "66666666-6666-6666-6666-666666666666")!
    var settings = AppSettings(
        selectedConfigurationID: firstID,
        configurations: [
            DesktopConfiguration(id: firstID, name: "One", assignments: ["m1": 42]),
            DesktopConfiguration(id: secondID, name: "Two", assignments: [:])
        ]
    )

    SettingsService.addMissingDisplayAssignments(&settings, displays: [display("m1"), display("m2")])

    try expect(settings.configurations[0].assignments["m1"] == 42, "existing assignments should not be overwritten")
    try expect(settings.configurations[0].assignments["m2"] == 5, "first collection should get display 2 desktop 5 when two displays reserve four collections")
    try expect(settings.configurations[1].assignments["m1"] == 2, "second collection should get display 1 desktop 2")
    try expect(settings.configurations[1].assignments["m2"] == 6, "second collection should get display 2 desktop 6 when two displays reserve four collections")
}

func testSettingsServiceCollectionMutations() throws {
    let displays = [display("m1"), display("m2")]
    let service = SettingsService()
    service.current = AppSettings(
        selectedConfigurationID: nil,
        configurations: [
            DesktopConfiguration(id: UUID(), name: "One", assignments: ["m1": 1, "m2": 3])
        ]
    )

    let added = service.addConfiguration(displays: displays, selectedConfiguration: service.current.configurations[0])
    try expect(service.current.configurations.count == 2, "add should append a collection")
    try expect(service.current.selectedConfigurationID == added.id, "added collection should become selected")

    service.setAutomaticSpaceManagementEnabled(true)
    try expect(service.current.automaticallyManageSpacesForCollections == true, "automatic Space management should persist through SettingsService")

    let didRename = try service.renameConfiguration(at: 1, to: " Work ")
    try expect(didRename == true, "rename should trim and report changes")
    try expect(service.current.configurations[1].name == "Work", "rename should store trimmed names")

    let moved = try service.moveConfiguration(from: 1, to: 0)
    try expect(moved.name == "Work", "move should return the moved collection")
    try expect(service.current.configurations[0].name == "Work", "move should reorder collections")

    try service.updateDesktopAssignment(configurationIndex: 0, displayID: "m1", desktopNumber: 9)
    try expect(service.current.configurations[0].assignments["m1"] == 9, "desktop assignment should update through the service")

    try service.removeConfiguration(at: 1)
    try expect(service.current.configurations.count == 1, "remove should delete a collection when more than one exists")
    do {
        try service.removeConfiguration(at: 0)
        throw TestFailure(description: "removing the last collection should fail")
    } catch SettingsMutationError.cannotRemoveLastCollection {
    }
}

func testWorkspaceNamingSettingsAndLabels() throws {
    let service = SettingsService()
    service.current = AppSettings(selectedConfigurationID: nil, configurations: [])

    service.setMonitorName("  Desk  ", displayID: "m1")
    service.setDesktopName("  Coding  ", desktopNumber: 4)
    try expect(service.current.monitorNames?["m1"] == "Desk", "monitor names should be trimmed")
    try expect(service.current.desktopNames?["4"] == "Coding", "desktop names should be trimmed")

    try expect(
        WorkspaceNameFormatter.monitorLabel(
            index: 0,
            systemName: "Studio Display",
            customName: nil,
            includeSystemNameForCustom: true
        ) == "M1 - Studio Display",
        "default monitor labels should include the macOS display name"
    )
    try expect(
        WorkspaceNameFormatter.monitorLabel(
            index: 0,
            systemName: "Studio Display",
            customName: "Desk",
            includeSystemNameForCustom: true
        ) == "M1 - Desk (Studio Display)",
        "detailed custom monitor labels should retain the physical display name"
    )
    try expect(
        WorkspaceNameFormatter.desktopLabel(number: 4, customName: "Coding") == "D4 - Coding",
        "desktop labels should include their stable number and custom name"
    )

    service.setMonitorName(" ", displayID: "m1")
    service.setDesktopName(nil, desktopNumber: 4)
    try expect(service.current.monitorNames == nil, "empty monitor names should remove the override")
    try expect(service.current.desktopNames == nil, "empty desktop names should remove the override")
}

func testSwitcherAppDisplayNameSettings() throws {
    let service = SettingsService()
    service.current = AppSettings(selectedConfigurationID: nil, configurations: [])

    service.setSwitcherAppDisplayName("  Codex  ", for: "com.openai.chat")
    try expect(
        service.current.switcherAppDisplayNames?["com.openai.chat"] == "Codex",
        "app display names should be trimmed"
    )

    service.setSwitcherAppDisplayName(" ", for: "com.openai.chat")
    try expect(
        service.current.switcherAppDisplayNames == nil,
        "empty app display names should remove the override"
    )
}

func testSettingsServiceShortcutConflicts() throws {
    let service = SettingsService()
    service.current = AppSettings(selectedConfigurationID: nil, configurations: [])

    do {
        try service.setShortcut(.defaultNext, for: .previous)
        throw TestFailure(description: "active shortcut duplicates should be rejected")
    } catch SettingsMutationError.duplicateShortcut {
    }

    service.disableShortcut(.previous)
    try expect(service.shortcut(for: .previous) == nil, "disabled shortcuts should not resolve to their defaults")
    try expect(
        !service.activeShortcuts().contains(.defaultPrevious),
        "disabled shortcuts should not be included among registered shortcuts"
    )

    try service.setShortcut(.defaultPrevious, for: .previous)
    try expect(service.shortcut(for: .previous) == .defaultPrevious, "assigning a shortcut should re-enable it")
    try expect(service.current.disabledShortcuts == nil, "re-enabling the last disabled shortcut should clean up stored state")

}

func testSettingsServiceBrowserPreference() throws {
    let configurationID = UUID()
    let service = SettingsService()
    service.current = AppSettings(
        selectedConfigurationID: configurationID,
        configurations: [
            DesktopConfiguration(id: configurationID, name: "One", assignments: [:])
        ]
    )
    let browser = LinkBrowserReference(
        id: "local.parall.firefox-work",
        name: "Firefox Work",
        bundlePath: "/Applications/Firefox Work.app"
    )

    try service.setPreferredBrowser(browser, configurationIndex: 0)
    let windowPerCollectionApp = SwitcherKnownApp(id: browser.id, name: browser.name)
    service.setSwitcherApplicationWindowPerCollection(windowPerCollectionApp, enabled: true)
    service.setLinkRoutingFallbackBrowser(browser)
    service.setLinkRoutingPreferredBrowserFamily("firefox")
    service.setLinkRoutingUseAnyAssignedBrowserFallback(false)

    try expect(service.current.configurations[0].preferredBrowser == browser, "collection browser preference should persist")
    try expect(
        service.isSwitcherApplicationWindowPerCollection(browser.id),
        "window-per-collection behavior should persist independently from assignments"
    )
    try expect(service.current.linkRoutingFallbackBrowser == browser, "fallback browser should persist")
    try expect(service.current.linkRoutingPreferredBrowserFamily == "firefox", "preferred browser family should persist")
    try expect(service.current.linkRoutingUseAnyAssignedBrowserFallback == false, "assigned browser fallback choice should persist")
}

func testSettingsQuickAccessAndCollectionAssignmentsCoexist() throws {
    let firstID = UUID(uuidString: "77777777-7777-7777-7777-777777777777")!
    let secondID = UUID(uuidString: "88888888-8888-8888-8888-888888888888")!
    let service = SettingsService()
    service.current = AppSettings(
        selectedConfigurationID: firstID,
        configurations: [
            DesktopConfiguration(id: firstID, name: "One", assignments: [:]),
            DesktopConfiguration(id: secondID, name: "Two", assignments: [:])
        ]
    )

    let app = known("code", "Code")
    let didAddNormal = try service.addSwitcherApplication(
        app,
        toCollectionKey: firstID.uuidString,
        quickAccessKey: "__every__"
    )
    let didAddEverywhere = try service.addSwitcherApplication(
        app,
        toCollectionKey: "__every__",
        quickAccessKey: "__every__"
    )
    try expect(didAddNormal, "app should be added to a normal collection")
    try expect(didAddEverywhere, "app should also be added to quick access")

    try expect(service.current.switcherCollectionApps?[firstID.uuidString] == [app], "quick access should preserve the normal collection assignment")
    try expect(service.current.switcherCollectionApps?["__every__"] == [app], "quick access should store its own membership")
}

func testSettingsForgetSwitcherApplicationRemovesEveryReference() throws {
    let firstID = UUID()
    let secondID = UUID()
    let target = known("local.parall.retired", "Retired App")
    let retained = known("com.example.kept", "Kept App")
    let service = SettingsService()
    service.current = AppSettings(
        selectedConfigurationID: firstID,
        configurations: [
            DesktopConfiguration(
                id: firstID,
                name: "One",
                assignments: [:],
                preferredBrowser: LinkBrowserReference(id: target.id, name: target.name, bundlePath: nil)
            ),
            DesktopConfiguration(id: secondID, name: "Two", assignments: [:])
        ]
    )
    service.current.switcherCollectionApps = [
        "__every__": [target, retained],
        firstID.uuidString: [target]
    ]
    service.current.switcherWindowPerCollectionApps = [target, retained]
    service.current.switcherBlocklist = [
        SwitcherBlockedApp(id: target.id, name: target.name),
        SwitcherBlockedApp(id: retained.id, name: retained.name)
    ]
    service.current.switcherAppDisplayNames = [target.id: "Old Alias", retained.id: "Kept Alias"]
    service.current.switcherAppUsageCounts = [target.id: 8, retained.id: 3]
    service.current.linkRoutingFallbackBrowser = LinkBrowserReference(
        id: "browser.fallback",
        name: "Fallback",
        bundlePath: target.id
    )

    let result = service.forgetSwitcherApplication(id: target.id)

    try expect(result.collectionAssignments == 2, "forget should remove every collection membership")
    try expect(result.windowPolicies == 1, "forget should remove the window-per-collection policy")
    try expect(result.hiddenEntries == 1, "forget should remove the hidden-app entry")
    try expect(result.displayNames == 1, "forget should remove the custom app name")
    try expect(result.browserOverrides == 2, "forget should clear exact and bundle-path browser overrides")
    try expect(result.legacyUsageEntries == 1, "forget should remove legacy usage data")
    try expect(
        (service.current.switcherCollectionApps ?? [:]).values.joined().allSatisfy { $0.id != target.id },
        "forgotten app must not remain in any collection"
    )
    try expect(
        (service.current.switcherWindowPerCollectionApps ?? []).contains(retained),
        "forget must preserve unrelated window policies"
    )
    try expect(
        (service.current.switcherBlocklist ?? []).contains { $0.id == retained.id },
        "forget must preserve unrelated hidden apps"
    )
    try expect(service.current.switcherAppDisplayNames?[retained.id] == "Kept Alias", "forget must preserve unrelated aliases")
    try expect(service.current.switcherAppUsageCounts?[retained.id] == 3, "forget must preserve unrelated legacy usage")
    try expect(service.current.configurations[0].preferredBrowser == nil, "forget should clear collection browser overrides")
    try expect(service.current.linkRoutingFallbackBrowser == nil, "forget should clear the global browser override")
}
