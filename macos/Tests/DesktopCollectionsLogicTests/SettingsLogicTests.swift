import AppKit
import Foundation

func testDebugLogIsPrivateAndLimited() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("DesktopCollectionsStorageTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let folder = root.appendingPathComponent("logs")
    let log = DesktopCollectionsDebugLog(folder: folder, maximumBytes: 200)
    for index in 0..<20 {
        log.append("entry \(index)")
    }
    let text = log.read()
    try expect(text.contains("entry 19") && !text.contains("entry 0\n"), "the newest entries should survive the limit")
    try expect(text.utf8.count <= 200, "the log should stay below its limit")

    let folderAttributes = try FileManager.default.attributesOfItem(atPath: folder.path)
    let fileAttributes = try FileManager.default.attributesOfItem(atPath: log.url.path)
    let folderMode = (folderAttributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
    let fileMode = (fileAttributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
    try expect(folderMode & 0o777 == 0o700, "private folders should use mode 0700")
    try expect(fileMode & 0o777 == 0o600, "private files should use mode 0600")

    try FileManager.default.removeItem(at: log.url)
    log.append("after deletion")
    try expect(log.read().contains("after deletion"), "deleting the log should start a new one")
    log.clear()
    try expect(log.read().isEmpty, "clearing should empty the log")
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
    let batches = SpaceSwitcher.modifierSeparatedDisplayBatches(
        configuration: work,
        displays: displays
    )
    try expect(
        batches.map { batch in batch.map { $0.id } } == [["1", "2"], ["3"]],
        "Control and Control+Option desktops should be dispatched as separate batches"
    )

    var large = work
    large.assignments["3"] = 21
    try expect(
        SpaceSwitcher.modifierSeparatedDisplayBatches(configuration: large, displays: displays)
            .map { batch in batch.map(\.id) } == [["1", "2"]],
        "a desktop without a shortcut should not stop the other displays from switching"
    )
    try expect(
        SpaceSwitcher.unreachableDesktops(configuration: large, displays: displays) == [21],
        "the desktop without a shortcut should be reported"
    )
}

func testActivityDaysFollowTheLocalCalendar() throws {
    let justAfterMidnight = Calendar.current.startOfDay(for: Date()).addingTimeInterval(60)
    var archive = UsageStatisticsArchive()
    archive.record(fingerprint: String(repeating: "a", count: 64), displayName: "Editor", at: justAfterMidnight)
    let today = try require(archive.snapshot(now: justAfterMidnight).recentDays.last, "expected a current day")

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let shownDay = calendar.dateComponents([.year, .month, .day], from: today.date)
    let localDay = Calendar.current.dateComponents([.year, .month, .day], from: justAfterMidnight)
    try expect(today.activationCount == 1, "today's use should be counted today")
    try expect(shownDay.day == localDay.day && shownDay.month == localDay.month, "days should change at local midnight")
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

    try expect(settings.windowSwitcherShortcut == .defaultWindowSwitcher, "missing window switcher shortcut should default to Option+Tab")
    try expect(settings.restoreShortcut == .defaultRestore, "restore shortcut should be backfilled")
    try expect(settings.disabledShortcuts == [.show], "explicitly disabled shortcuts should survive default backfilling")
    try expect(settings.configurations[0].assignments["m2"] == 5, "normalization should add missing display assignments")
    try expect(settings.configurations[0].preferredBrowser == nil, "collections should decode with automatic browser selection")
    try expect(settings.linkRoutingUseAnyAssignedBrowserFallback == true, "loaded settings should use assigned browser fallback by default")
    try expect(settings.codeLinkRoutingEnabled == true, "VS Code link routing should be enabled by default")
    try expect(settings.sanitizeIncomingAppLinks == true, "incoming app-link sanitization should be on by default")
    try expect(settings.automaticallyManageSpacesForCollections == true, "automatic Space management should be on by default")
    try expect(settings.switcherConnectQuickAccessDuplicates == true, "Quick Access duplicate connections should be on by default")
    try expect(settings.switcherFitIconSizesToAvailableSpace == true, "switcher screen-fit icon sizing should be on by default")
    try expect(settings.switcherUsageIconSizeRange == .defaultUsage, "usage icon sizing should use the default range")
    try expect(settings.switcherFitToSpaceIconSizeRange == .defaultFitToSpace, "fit-to-space sizing should use the default range")
    try expect(settings.switcherUsageTrackingEnabled == true, "adaptive sizing should keep local usage tracking enabled")
    try expect(settings.switcherSearchAllCollections == true, "switcher search should include every collection by default")

    settings.automaticallyManageSpacesForCollections = false
    SettingsStore.prepareLoadedSettings(&settings, displays: [display("m1"), display("m2")])
    try expect(settings.automaticallyManageSpacesForCollections == false, "an explicit manual Space choice should be preserved")
}

func testLoadedShortcutConflictsAreDisabledDeterministically() throws {
    let configuration = DesktopConfiguration(id: UUID(), name: "One", assignments: [:])
    var settings = AppSettings(
        selectedConfigurationID: configuration.id,
        configurations: [configuration]
    )
    settings.previousShortcut = KeyboardShortcut(
        keyCode: 18,
        modifierRawValue: KeyboardShortcut.defaultPrevious.modifierRawValue,
        keyName: "1"
    )
    settings.nextShortcut = KeyboardShortcut(
        keyCode: 12,
        modifierRawValue: KeyboardShortcut.defaultNext.modifierRawValue,
        keyName: "Q"
    )
    settings.showShortcut = KeyboardShortcut(
        keyCode: 12,
        modifierRawValue: KeyboardShortcut.defaultNext.modifierRawValue,
        keyName: "Relabeled Q"
    )

    SettingsStore.prepareLoadedSettings(&settings, displays: [display("m1")])

    try expect(
        settings.disabledShortcuts == [.previous, .show],
        "load migration should disable reserved shortcuts and the later physical duplicate"
    )
}

func testOnboardingConsentPolicy() throws {
    var settings = AppSettings(selectedConfigurationID: nil, configurations: [])
    try expect(
        OnboardingPolicy.requiresOnboarding(settings: settings),
        "new settings should require consent"
    )

    settings.onboardingVersion = OnboardingPolicy.currentVersion - 1
    try expect(
        OnboardingPolicy.requiresOnboarding(settings: settings),
        "older consent screens should be shown again when their meaning changes"
    )

    settings.onboardingVersion = OnboardingPolicy.currentVersion
    try expect(
        !OnboardingPolicy.requiresOnboarding(settings: settings),
        "current consent should not be requested again"
    )

    let choices = OnboardingChoices()
    try expect(choices.requestAccessibility, "Accessibility should be offered by default")
    try expect(choices.startAtLogin, "Start at Login should be offered by default")
    try expect(choices.routeCodeLinks, "VS Code routing should be offered by default")
    try expect(choices.storeUsageStatistics, "local usage statistics should be offered by default")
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

    let first = service.current.configurations[0]
    let added = service.addConfiguration(displays: displays, template: first)
    try expect(service.current.configurations.map(\.id) == [first.id, added.id], "add should append a collection")
    try expect(service.current.selectedConfigurationID == first.id, "adding a collection must not switch to it")

    service.setAutomaticSpaceManagementEnabled(true)
    try expect(service.current.automaticallyManageSpacesForCollections == true, "automatic Space management should persist through SettingsService")

    let didRename = try service.renameConfiguration(at: 1, to: " Work ")
    try expect(didRename == true, "rename should trim and report changes")
    try expect(service.current.configurations[1].name == "Work", "rename should store trimmed names")

    let moved = try service.moveConfiguration(from: 1, to: 0)
    try expect(moved.name == "Work", "move should return the moved collection")
    try expect(service.current.configurations[0].name == "Work", "move should reorder collections")
    try expect(service.current.selectedConfigurationID == first.id, "changing the order must not switch to another collection")

    try service.updateDesktopAssignment(configurationIndex: 0, displayID: "m1", desktopNumber: 9)
    try expect(service.current.configurations[0].assignments["m1"] == 9, "desktop assignment should update through the service")

    let removedID = service.current.configurations[1].id.uuidString
    let retainedID = service.current.configurations[0].id.uuidString
    let removedApp = known("com.example.removed", "Removed")
    let retainedApp = known("com.example.retained", "Retained")
    let globalApp = known("com.example.global", "Global")
    service.current.switcherCollectionApps = [
        removedID: [removedApp],
        retainedID: [retainedApp],
        "__global__": [globalApp]
    ]
    try service.removeConfiguration(at: 1)
    try expect(service.current.configurations.count == 1, "remove should delete a collection when more than one exists")
    try expect(service.current.switcherCollectionApps?[removedID] == nil, "remove should delete the orphaned app bucket")
    try expect(service.current.switcherCollectionApps?[retainedID] == [retainedApp], "remove should retain surviving collection apps")
    try expect(service.current.switcherCollectionApps?["__global__"] == [globalApp], "remove should retain global app buckets")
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
    let searchOnly = AppCoordinator.switcherSearchOnlyKey
    let quickAccess = AppCoordinator.switcherQuickAccessKey
    let places = { Set((service.current.switcherCollectionApps ?? [:]).filter { $0.value == [app] }.keys) }
    service.setSwitcherApplication(app, inCollectionKey: firstID.uuidString, isOn: true)
    service.setSwitcherApplication(app, inCollectionKey: quickAccess, isOn: true)
    service.setSwitcherApplication(app, inCollectionKey: quickAccess, isOn: true)
    try expect(places() == [firstID.uuidString, quickAccess], "an app can be in a collection and in Quick Access, but only once")

    service.setSwitcherApplication(app, inCollectionKey: searchOnly, isOn: true)
    try expect(places() == [searchOnly], "an app that only shows up in the search has no other place")
    service.setSwitcherApplication(app, inCollectionKey: secondID.uuidString, isOn: true)
    try expect(places() == [secondID.uuidString], "another place should end \"Only in search\"")

    service.setSwitcherApplication(app, inCollectionKey: UUID().uuidString, isOn: true)
    try expect(places() == [secondID.uuidString], "a collection that is gone must not come back")
    service.setSwitcherApplication(app, inCollectionKey: secondID.uuidString, isOn: false)
    try expect(service.current.switcherCollectionApps == nil, "no empty list should stay in the file")

    service.setSwitcherApplication(app, inCollectionKey: firstID.uuidString, isOn: true)
    service.setSwitcherApplicationHidden(app, isHidden: true)
    try expect(places() == [firstID.uuidString], "a hidden app keeps its places for later")
    service.setSwitcherApplication(app, inCollectionKey: secondID.uuidString, isOn: false)
    try expect(service.current.switcherBlocklist?.map(\.id) == ["code"], "taking an app out does not show it")
    service.setSwitcherApplication(app, inCollectionKey: secondID.uuidString, isOn: true)
    try expect(service.current.switcherBlocklist == nil, "a new place shows a hidden app again")
    try expect(places() == [firstID.uuidString, secondID.uuidString], "its old places come back")
}

func testSettingsAllDesktopsPolicyCanBeToggled() throws {
    let service = SettingsService()
    let app = known("com.example.global", "Global App")

    service.setSwitcherApplicationAssignedToAllDesktops(app, enabled: true)
    try expect(service.isSwitcherApplicationAssignedToAllDesktops(app.id), "enabling should persist the All Desktops marker")

    service.setSwitcherApplicationAssignedToAllDesktops(app, enabled: false)
    try expect(!service.isSwitcherApplicationAssignedToAllDesktops(app.id), "disabling should remove the All Desktops marker")
    try expect(service.current.switcherAllDesktopsApps == nil, "an empty All Desktops policy list should not be persisted")
}
