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
        print("DesktopCollectionsLogicTests: \(passed) passed")
    }
}

func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    guard try condition() else {
        throw TestFailure(description: message)
    }
}

func require<Value>(_ value: Value?, _ message: String) throws -> Value {
    guard let value else {
        throw TestFailure(description: message)
    }
    return value
}

func expectThrows<Failure: Error & Equatable>(
    _ expected: Failure,
    _ operation: () throws -> Void
) throws {
    do {
        try operation()
        throw TestFailure(description: "Expected \(expected) to be thrown")
    } catch let error as Failure {
        try expect(error == expected, "Expected \(expected), received \(error)")
    }
}

/// Lives as long as the tests, like the real one, because its parts refer to it without keeping it alive.
let testApp = AppCoordinator()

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

func makeRows(
    mode: SwitcherEverywhereAppsDisplayMode,
    collectionApps: [String: [SwitcherKnownApp]]? = nil,
    blockedIDs: Set<String> = [],
    runningItems: [SwitcherModelRunningItem]? = nil,
    allDesktopsAppIDs: Set<String> = [],
    equivalentStoredIDs: @escaping (String) -> Set<String> = { [$0] },
    identityQueryForStoredID: ((String) -> SwitcherIdentityQuery)? = nil
) -> [SwitcherCollectionRow] {
    makeModel(
        mode: mode,
        collectionApps: collectionApps,
        blockedIDs: blockedIDs,
        runningItems: runningItems,
        allDesktopsAppIDs: allDesktopsAppIDs,
        equivalentStoredIDs: equivalentStoredIDs,
        identityQueryForStoredID: identityQueryForStoredID
    ).rows
}

func makeModel(
    mode: SwitcherEverywhereAppsDisplayMode,
    collectionApps: [String: [SwitcherKnownApp]]? = nil,
    blockedIDs: Set<String> = [],
    runningItems: [SwitcherModelRunningItem]? = nil,
    allDesktopsAppIDs: Set<String> = [],
    equivalentStoredIDs: @escaping (String) -> Set<String> = { [$0] },
    identityQueryForStoredID: ((String) -> SwitcherIdentityQuery)? = nil
) -> SwitcherCollectionModel {
    let context = switcherBuilderContext()
    return SwitcherModelBuilder(
        configurations: context.configurations,
        collectionApps: collectionApps ?? context.collectionApps,
        blockedIDs: blockedIDs,
        includeBlocked: false,
        runningItems: runningItems ?? context.runningItems,
        everywhereMode: mode,
        quickAccessKey: "__every__",
        searchOnlyKey: "__search__",
        allDesktopsAppIDs: allDesktopsAppIDs,
        everywhereConfiguration: context.everywhereConfiguration,
        itemForStoredApp: { entry, runningItem in
            runningItem?.item ?? item(entry.id, entry.name)
        },
        sortItems: { lhs, rhs in
            lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        },
        identityQueryForStoredID: identityQueryForStoredID ?? { storedID in
            let identifiers = equivalentStoredIDs(storedID).union([storedID])
            return SwitcherIdentityQuery(
                directIdentifiers: identifiers,
                aliasIdentifiers: identifiers
            )
        }
    ).buildModel()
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
        DesktopConfiguration(id: everywhereID, name: "Quick Access", assignments: [:]),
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
