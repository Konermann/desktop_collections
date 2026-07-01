import AppKit
import Foundation

struct TestFailure: Error, CustomStringConvertible {
    var description: String
}

struct TestSuite {
    private var passed = 0

    mutating func run(_ name: String, _ test: () throws -> Void) throws {
        do {
            try test()
            passed += 1
            print("PASS \(name)")
        } catch {
            throw TestFailure(description: "FAIL \(name): \(error)")
        }
    }

    func finish() {
        print("SpaceSetsLogicTests: \(passed) passed")
    }
}

do {
    var suite = TestSuite()
    try suite.run("default desktop assignments", testDefaultDesktopAssignments)
    try suite.run("desktop shortcut descriptors", testDesktopShortcutDescriptors)
    try suite.run("settings schema migration", testSettingsSchemaMigration)
    try suite.run("settings reset desktop assignments", testSettingsResetDesktopAssignments)
    try suite.run("settings add missing display assignments", testSettingsAddMissingDisplayAssignments)
    try suite.run("settings service collection mutations", testSettingsServiceCollectionMutations)
    try suite.run("settings service shortcut conflicts", testSettingsServiceShortcutConflicts)
    try suite.run("settings service every collection assignment wins", testSettingsServiceEveryCollectionAssignmentWins)
    try suite.run("switcher row hidden mode", testSwitcherRowsHiddenMode)
    try suite.run("switcher row merged mode", testSwitcherRowsMergedMode)
    try suite.run("switcher row top mode", testSwitcherRowsTopMode)
    try suite.run("switcher row blocklist filtering", testSwitcherRowsBlocklistFiltering)
    try suite.run("switcher row alias assignment", testSwitcherRowsAliasAssignment)
    try suite.run("switcher row multi collection assignment", testSwitcherRowsMultiCollectionAssignment)
    try suite.run("switcher displayed rows include everywhere", testSwitcherDisplayedRowsIncludeEverywhere)
    try suite.run("switcher displayed rows use everywhere return row", testSwitcherDisplayedRowsUseEverywhereReturnRow)
    try suite.run("switcher layout scales up without wrapping", testSwitcherLayoutScalesUpWithoutWrapping)
    try suite.run("switcher layout shrinks before adding rows", testSwitcherLayoutShrinksBeforeAddingRows)
    try suite.run("switcher modifiers return from everywhere row", testSwitcherModifiersReturnFromEverywhereRow)
    try suite.run("switcher modifiers option returns from everywhere row", testSwitcherModifiersOptionReturnsFromEverywhereRow)
    try suite.run("switcher window visibility unknown is usable", testSwitcherWindowVisibilityUnknownIsUsable)
    try suite.run("switcher window visibility detects normal windows", testSwitcherWindowVisibilityDetectsNormalWindows)
    try suite.run("switcher placement formatter unknown windows", testSwitcherPlacementFormatterUnknownWindows)
    try suite.run("switcher placement formatter misplaced suggestion", testSwitcherPlacementFormatterMisplacedSuggestion)
    try suite.run("switcher placement formatter accepts one correct window", testSwitcherPlacementFormatterAcceptsOneCorrectWindow)
    suite.finish()
} catch {
    fputs("\(error)\n", stderr)
    exit(1)
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else {
        throw TestFailure(description: message)
    }
}

func display(_ id: String, name: String = "Display") -> DisplayInfo {
    DisplayInfo(id: id, name: name, frame: .zero)
}

func item(_ id: String, _ name: String) -> SwitcherItem {
    SwitcherItem(id: id, name: name, application: nil, launchURL: nil, iconPath: nil)
}

func known(_ id: String, _ name: String) -> SwitcherKnownApp {
    SwitcherKnownApp(id: id, name: name)
}

func itemNames(_ row: SwitcherCollectionRow) -> Set<String> {
    Set(row.items.map(\.name))
}

func makePlacementFormatter() -> SwitcherPlacementStatusFormatter {
    let locations: [SpaceID: SwitcherSpaceLocation] = [
        10: SwitcherSpaceLocation(displayIndex: 0, desktopNumber: 1, spaceID: 10, label: "M1 D1"),
        20: SwitcherSpaceLocation(displayIndex: 0, desktopNumber: 2, spaceID: 20, label: "M1 D2"),
        30: SwitcherSpaceLocation(displayIndex: 1, desktopNumber: 5, spaceID: 30, label: "M2 D5")
    ]
    return SwitcherPlacementStatusFormatter { locations[$0] }
}

func placement(
    windowID: WindowID,
    spaceIDs: [SpaceID],
    expectedSpaceIDs: [SpaceID] = [],
    suggestedTargetSpaceID: SpaceID? = nil
) -> SwitcherWindowPlacementSummary {
    SwitcherWindowPlacementSummary(
        windowID: windowID,
        spaceIDs: spaceIDs,
        expectedSpaceIDs: expectedSpaceIDs,
        suggestedTargetSpaceID: suggestedTargetSpaceID
    )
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
}

func requireShortcut(_ desktopNumber: Int) throws -> (keyCode: CGKeyCode, usesOption: Bool) {
    guard let descriptor = SpaceSwitcher.desktopShortcutDescriptor(forDesktopNumber: desktopNumber) else {
        throw TestFailure(description: "missing shortcut for desktop \(desktopNumber)")
    }
    return descriptor
}

func testSettingsSchemaMigration() throws {
    let configurationID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    let json = """
    {
      "selectedConfigurationID": "\(configurationID.uuidString)",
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
    try expect(settings.schemaVersion == 0, "missing schemaVersion should decode as legacy schema 0")

    SettingsStore.prepareLoadedSettings(&settings, displays: [display("m1"), display("m2")])

    try expect(settings.schemaVersion == AppSettings.currentSchemaVersion, "migration should stamp current schema version")
    try expect(settings.switcherCollectionAppsAreManual == true, "legacy app assignment mode should migrate to manual")
    try expect(settings.windowSwitcherShortcut == .defaultWindowSwitcher, "legacy window switcher shortcut should default to Option+Tab")
    try expect(settings.restoreShortcut == .defaultRestore, "restore shortcut should be backfilled")
    try expect(settings.configurations[0].assignments["m2"] == 5, "normalization should add missing display assignments")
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

func testSettingsServiceShortcutConflicts() throws {
    let service = SettingsService()
    service.current = AppSettings(selectedConfigurationID: nil, configurations: [])

    do {
        try service.setShortcut(.defaultNext, for: .previous)
        throw TestFailure(description: "active shortcut duplicates should be rejected")
    } catch SettingsMutationError.duplicateShortcut {
    }

    try service.setShortcut(.defaultNext, for: .nativeCommandTab)
    try expect(service.current.nativeCommandTabShortcut == .defaultNext, "inactive stored shortcut may duplicate active shortcuts")
}

func testSettingsServiceEveryCollectionAssignmentWins() throws {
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
        everyCollectionKey: "__every__"
    )
    let didAddEverywhere = try service.addSwitcherApplication(
        app,
        toCollectionKey: "__every__",
        everyCollectionKey: "__every__"
    )
    try expect(didAddNormal, "app should be added to a normal collection")
    try expect(didAddEverywhere, "app should then be movable to every collection")

    try expect(service.current.switcherCollectionApps?[firstID.uuidString]?.isEmpty != false, "every collection assignment should remove normal assignment")
    try expect(service.current.switcherCollectionApps?["__every__"] == [app], "every collection assignment should store the app once")
    try expect(service.isSwitcherApplicationAssignedToEveryCollection("code", everyCollectionKey: "__every__"), "service should detect every collection assignments")
}

func testSwitcherPlacementFormatterUnknownWindows() throws {
    let formatter = makePlacementFormatter()
    let status = formatter.status(appName: "Code", placements: [], expectedSpaceIDs: [10, 30])

    try expect(status.isMisplaced == false, "apps without reported windows should not be marked misplaced")
    try expect(status.note == "Desktop unknown", "missing window spaces should use the unknown desktop note")
    try expect(status.detail.contains("Code: no Space-managed windows reported"), "detail should explain missing windows")
    try expect(status.detail.contains("M1 D1") && status.detail.contains("M2 D5"), "detail should still include expected spaces")
}

func testSwitcherPlacementFormatterMisplacedSuggestion() throws {
    let formatter = makePlacementFormatter()
    let status = formatter.status(
        appName: "Code",
        placements: [
            placement(windowID: 1, spaceIDs: [20], suggestedTargetSpaceID: 10)
        ],
        expectedSpaceIDs: [10]
    )

    try expect(status.isMisplaced, "a managed window with no expected spaces should be misplaced")
    try expect(status.note == "M1 D2\n-> M1 D1", "note should show current and suggested desktop")
    try expect(status.detail.contains("Code is on M1 D2"), "detail should include current desktop")
    try expect(status.detail.contains("expected M1 D1"), "detail should include expected desktop")
    try expect(status.detail.contains("Move a window to M1 D1"), "detail should include same-monitor suggestion")
}

func testSwitcherPlacementFormatterAcceptsOneCorrectWindow() throws {
    let formatter = makePlacementFormatter()
    let status = formatter.status(
        appName: "Finder",
        placements: [
            placement(windowID: 1, spaceIDs: [20], suggestedTargetSpaceID: 10),
            placement(windowID: 2, spaceIDs: [10], expectedSpaceIDs: [10])
        ],
        expectedSpaceIDs: [10]
    )

    try expect(status.isMisplaced == false, "one window in the expected collection should be enough")
    try expect(status.note == "M1 D1", "note should prefer the correct collection space")
    try expect(status.detail.contains("selected collection on M1 D1"), "detail should identify the matching window")
    try expect(status.detail.contains("Other windows are on M1 D2"), "detail should report other windows separately")
}

func testSwitcherRowsHiddenMode() throws {
    let rows = makeRows(mode: .hidden)
    try expect(rows.count == 2, "hidden mode should only render collection rows")
    try expect(itemNames(rows[0]) == ["Alpha", "Unknown"], "collection 1 should show assigned and unknown apps")
    try expect(itemNames(rows[1]) == ["Beta"], "collection 2 should show its assigned app")
}

func testSwitcherRowsMergedMode() throws {
    let rows = makeRows(mode: .mergedIntoCollections)
    try expect(rows.count == 2, "merged mode should only render collection rows")
    try expect(itemNames(rows[0]) == ["Alpha", "Shared", "Unknown"], "collection 1 should merge shared apps")
    try expect(itemNames(rows[1]) == ["Beta", "Shared"], "collection 2 should merge shared apps")
}

func testSwitcherRowsTopMode() throws {
    let rows = makeRows(mode: .separateTopRow)
    try expect(rows.count == 3, "top mode should render an extra everywhere row")
    try expect(rows[0].isEverywhereRow, "first row should be the everywhere row")
    try expect(itemNames(rows[0]) == ["Shared"], "everywhere row should contain shared apps")
    try expect(itemNames(rows[1]) == ["Alpha", "Unknown"], "collection 1 should not duplicate shared apps")
    try expect(itemNames(rows[2]) == ["Beta"], "collection 2 should not duplicate shared apps")
}

func testSwitcherRowsBlocklistFiltering() throws {
    let context = switcherBuilderContext()
    let rows = makeRows(
        mode: .mergedIntoCollections,
        collectionApps: [
            context.configurations[0].id.uuidString: [known("blocked", "Blocked")],
            "__every__": [known("shared", "Shared")]
        ],
        blockedIDs: ["blocked", "shared"],
        runningItems: [
            runningItem(id: "blocked", name: "Blocked"),
            runningItem(id: "shared", name: "Shared")
        ]
    )

    try expect(rows.count == 2, "blocklist test should render collection rows")
    try expect(rows[0].items.isEmpty, "blocked assigned apps should not be shown or re-added as unknown")
    try expect(rows[1].items.isEmpty, "blocked shared apps should not be merged")
}

func testSwitcherRowsAliasAssignment() throws {
    let context = switcherBuilderContext()
    let rows = makeRows(
        mode: .hidden,
        collectionApps: [
            context.configurations[0].id.uuidString: [known("alias-alpha", "Stored Alpha")]
        ],
        runningItems: [
            runningItem(id: "alpha", name: "Alpha", aliases: ["alias-alpha"])
        ]
    )

    try expect(rows.count == 2, "alias assignment should keep normal collection rows")
    try expect(itemNames(rows[0]) == ["Alpha"], "stored alias should resolve to the running app")
    try expect(rows[0].items.first?.id == "alpha", "resolved alias should use the running app identity")
    try expect(rows[1].items.isEmpty, "alias-resolved app should not be re-added as unknown elsewhere")
}

func testSwitcherRowsMultiCollectionAssignment() throws {
    let context = switcherBuilderContext()
    let rows = makeRows(
        mode: .hidden,
        collectionApps: [
            context.configurations[0].id.uuidString: [known("gamma", "Gamma")],
            context.configurations[1].id.uuidString: [known("gamma", "Gamma")]
        ],
        runningItems: [
            runningItem(id: "gamma", name: "Gamma")
        ]
    )

    try expect(rows.count == 2, "multi-collection assignment should keep collection rows")
    try expect(itemNames(rows[0]) == ["Gamma"], "first collection should include the assigned app")
    try expect(itemNames(rows[1]) == ["Gamma"], "second collection should include the same assigned app")
}

func testSwitcherDisplayedRowsIncludeEverywhere() throws {
    let rows = makeRows(mode: .separateTopRow)

    let displayedRows = SwitcherRowDisplayPlanner.displayedRows(
        rows: rows,
        selectedIndex: 1,
        returnIndexFromEverywhere: nil,
        selectedConfigurationID: rows[1].configuration.id
    )

    try expect(
        displayedRows == [
            SwitcherDisplayedRowPlan(rowIndex: 0, role: "everywhere"),
            SwitcherDisplayedRowPlan(rowIndex: 2, role: "previous"),
            SwitcherDisplayedRowPlan(rowIndex: 1, role: "current")
        ],
        "selected collection should render everywhere, previous, and current rows without duplicate neighbors"
    )
}

func testSwitcherDisplayedRowsUseEverywhereReturnRow() throws {
    let rows = makeRows(mode: .separateTopRow)

    let displayedRows = SwitcherRowDisplayPlanner.displayedRows(
        rows: rows,
        selectedIndex: 0,
        returnIndexFromEverywhere: 2,
        selectedConfigurationID: rows[1].configuration.id
    )

    try expect(
        displayedRows == [
            SwitcherDisplayedRowPlan(rowIndex: 0, role: "current"),
            SwitcherDisplayedRowPlan(rowIndex: 2, role: "next")
        ],
        "everywhere selection should show the return collection row beneath it"
    )
}

func testSwitcherLayoutScalesUpWithoutWrapping() throws {
    let row = layoutRow(itemCount: 3, name: "Current")
    let engine = SwitcherLayoutEngine(
        visibleFrame: NSRect(x: 0, y: 0, width: 1600, height: 1000),
        displayedRows: [SwitcherLayoutRow(row: row, role: "current")],
        selectedRowID: row.configuration.id,
        orderedDisplayIDs: ["m1"]
    )

    let metrics = engine.metrics()

    try expect(metrics.currentAppearance.itemSize.width > 98, "few apps should allow current row icons to grow")
    try expect(metrics.currentAppearance.itemSize.width <= 196.01, "current row icons should stay within the 2x cap")
    try expect(metrics.iconColumns >= 3, "scaling should preserve the base one-row column count")
    try expect(metrics.panelWidth <= 1520, "panel should fit within visible width minus margin")
}

func testSwitcherLayoutShrinksBeforeAddingRows() throws {
    let row = layoutRow(itemCount: 6, name: "Crowded")
    let engine = SwitcherLayoutEngine(
        visibleFrame: NSRect(x: 0, y: 0, width: 420, height: 260),
        displayedRows: [SwitcherLayoutRow(row: row, role: "current")],
        selectedRowID: row.configuration.id,
        orderedDisplayIDs: ["m1"]
    )

    let metrics = engine.metrics()

    try expect(abs(metrics.currentAppearance.itemSize.width - 98) < 0.01, "narrow layouts should stay at base scale before wrapping")
    try expect(metrics.iconColumns >= 1, "narrow layouts should still expose at least one column")
    try expect(metrics.panelWidth <= 340.01, "panel should fit within the narrow visible width margin")
    try expect(metrics.panelHeight <= 180.01, "panel should fit within the constrained visible height margin")
}

func testSwitcherModifiersReturnFromEverywhereRow() throws {
    var stateMachine = SwitcherModifierStateMachine()
    stateMachine.reset(commandDown: false, optionDown: true)

    try expect(
        stateMachine.actions(commandDown: true, optionDown: true, selectedRowIsEverywhere: false) == [.selectEverywhereRow],
        "pressing Command while holding Option should select the Everywhere row"
    )
    try expect(
        stateMachine.actions(commandDown: false, optionDown: true, selectedRowIsEverywhere: true) == [.returnFromEverywhereRow],
        "releasing Command while still holding Option should return to the previous collection row"
    )
}

func testSwitcherModifiersOptionReturnsFromEverywhereRow() throws {
    var stateMachine = SwitcherModifierStateMachine()
    stateMachine.reset(commandDown: false, optionDown: false)

    try expect(
        stateMachine.actions(commandDown: false, optionDown: true, selectedRowIsEverywhere: true) == [.returnFromEverywhereRow],
        "pressing Option on the Everywhere row should return to the previous collection row"
    )
}

func testSwitcherWindowVisibilityUnknownIsUsable() throws {
    let status = SwitcherActivationService.visibleNormalWindowStatus(processID: 42, windowInfo: nil)

    try expect(status == .unknown, "missing CGWindow data should be represented as unknown")
    try expect(status.isVisibleOrUnknown, "unknown visibility should still allow app activation/opening")
}

func testSwitcherWindowVisibilityDetectsNormalWindows() throws {
    let normalWindow: [String: Any] = [
        kCGWindowLayer as String: NSNumber(value: 0),
        kCGWindowOwnerPID as String: NSNumber(value: 42),
        kCGWindowBounds as String: [
            "Width": NSNumber(value: 640),
            "Height": NSNumber(value: 480)
        ]
    ]
    let tinyWindow: [String: Any] = [
        kCGWindowLayer as String: NSNumber(value: 0),
        kCGWindowOwnerPID as String: NSNumber(value: 43),
        kCGWindowBounds as String: [
            "Width": NSNumber(value: 8),
            "Height": NSNumber(value: 8)
        ]
    ]

    try expect(
        SwitcherActivationService.visibleNormalWindowStatus(processID: 42, windowInfo: [normalWindow, tinyWindow]) == .visible,
        "a matching normal window should be visible"
    )
    try expect(
        SwitcherActivationService.visibleNormalWindowStatus(processID: 43, windowInfo: [tinyWindow]) == .noVisibleWindow,
        "tiny utility windows should not count as visible normal windows"
    )
    try expect(
        SwitcherActivationService.visibleNormalWindowStatus(processID: 44, windowInfo: [normalWindow]) == .noVisibleWindow,
        "missing app windows should report no visible window"
    )
}

func makeRows(
    mode: SwitcherEverywhereAppsDisplayMode,
    collectionApps: [String: [SwitcherKnownApp]]? = nil,
    blockedIDs: Set<String> = [],
    runningItems: [SwitcherModelRunningItem]? = nil
) -> [SwitcherCollectionRow] {
    let context = switcherBuilderContext()
    return SwitcherModelBuilder(
        configurations: context.configurations,
        collectionApps: collectionApps ?? context.collectionApps,
        blockedIDs: blockedIDs,
        includeBlocked: false,
        runningItems: runningItems ?? context.runningItems,
        everywhereMode: mode,
        everyCollectionKey: "__every__",
        everywhereConfiguration: context.everywhereConfiguration,
        itemForStoredApp: { entry, runningItem in
            runningItem?.item ?? item(entry.id, entry.name)
        },
        sortItems: { lhs, rhs in
            lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    ).buildRows()
}

func switcherBuilderContext() -> (
    configurations: [DesktopConfiguration],
    everywhereConfiguration: DesktopConfiguration,
    collectionApps: [String: [SwitcherKnownApp]],
    runningItems: [SwitcherModelRunningItem]
) {
    let firstID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    let secondID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    let everywhereID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
    let configurations = [
        DesktopConfiguration(id: firstID, name: "One", assignments: ["m1": 1]),
        DesktopConfiguration(id: secondID, name: "Two", assignments: ["m1": 2])
    ]
    return (
        configurations,
        DesktopConfiguration(id: everywhereID, name: "Everywhere Apps", assignments: [:]),
        [
            firstID.uuidString: [known("alpha", "Alpha")],
            secondID.uuidString: [known("beta", "Beta")],
            "__every__": [known("shared", "Shared")]
        ],
        [
            runningItem(id: "alpha", name: "Alpha", aliases: ["alias-alpha"]),
            runningItem(id: "beta", name: "Beta"),
            runningItem(id: "shared", name: "Shared"),
            runningItem(id: "unknown", name: "Unknown")
        ]
    )
}

func runningItem(id: String, name: String, aliases: Set<String> = []) -> SwitcherModelRunningItem {
    SwitcherModelRunningItem(id: id, aliases: aliases.union([id]), item: item(id, name))
}

func layoutRow(itemCount: Int, name: String) -> SwitcherCollectionRow {
    let configurationID = UUID()
    let items = (0..<itemCount).map { index in
        item("app-\(index)", "App \(index + 1)")
    }
    return SwitcherCollectionRow(
        configurationIndex: 0,
        configuration: DesktopConfiguration(
            id: configurationID,
            name: name,
            assignments: ["m1": 1]
        ),
        items: items
    )
}
