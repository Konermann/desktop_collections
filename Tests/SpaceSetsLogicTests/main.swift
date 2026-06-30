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
    try suite.run("switcher row hidden mode", testSwitcherRowsHiddenMode)
    try suite.run("switcher row merged mode", testSwitcherRowsMergedMode)
    try suite.run("switcher row top mode", testSwitcherRowsTopMode)
    try suite.run("switcher row blocklist filtering", testSwitcherRowsBlocklistFiltering)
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
