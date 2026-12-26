import AppKit
import CoreGraphics
import Foundation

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
    try expect(status.note == "M1 D2\n→ M1 D1", "note should show current and suggested desktop")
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

func testSwitcherWindowPresenceResolution() throws {
    let expectedSpaceIDs: Set<SpaceID> = [10, 20]

    try expect(
        SwitcherWindowPresenceResolver.presence(
            expectedSpaceIDs: expectedSpaceIDs,
            reportedWindowSpaceIDs: [[30], [20], nil]
        ) == .present,
        "one window in the selected collection should make the application present"
    )
    try expect(
        SwitcherWindowPresenceResolver.presence(
            expectedSpaceIDs: expectedSpaceIDs,
            reportedWindowSpaceIDs: [[30], [40]]
        ) == .absent,
        "fully reported windows outside the selected collection should be absent"
    )
    try expect(
        SwitcherWindowPresenceResolver.presence(
            expectedSpaceIDs: expectedSpaceIDs,
            reportedWindowSpaceIDs: [[30], nil]
        ) == .unknown,
        "an unreadable window should prevent a definite absence result"
    )
}

func testSwitcherPlacementCacheKeyIncludesAssignments() throws {
    let configurationID = UUID()
    let first = DesktopConfiguration(
        id: configurationID,
        name: "Work",
        assignments: ["m2": 3, "m1": 1]
    )
    let reordered = DesktopConfiguration(
        id: configurationID,
        name: "Work",
        assignments: ["m1": 1, "m2": 3]
    )
    let changed = DesktopConfiguration(
        id: configurationID,
        name: "Work",
        assignments: ["m1": 2, "m2": 3]
    )

    let firstKey = SwitcherPlacementCacheKey.make(generation: 4, configuration: first, processID: 42)
    try expect(
        firstKey == SwitcherPlacementCacheKey.make(generation: 4, configuration: reordered, processID: 42),
        "placement cache keys should be deterministic regardless of dictionary order"
    )
    try expect(
        firstKey != SwitcherPlacementCacheKey.make(generation: 4, configuration: changed, processID: 42),
        "editing a desktop assignment should invalidate the cached placement status"
    )
}

func testSwitcherKnownWindowsBuilderTracksLookupFailures() throws {
    enum LookupFailure: Error {
        case unavailable
    }

    let snapshot = SwitcherKnownWindowsBuilder.make(ids: [10, 20]) { windowID in
        if windowID == 20 {
            throw LookupFailure.unavailable
        }
        return [100]
    }

    try expect(!snapshot.isComplete, "a failed Space membership lookup should make fresh inventory incomplete")
    try expect(snapshot.spaceIDs == [100], "successful Space memberships should remain available")
    try expect(snapshot.spaceIDsByWindowID[20] == [], "failed windows should retain an explicit empty membership")
}

func testUnexpectedPlacementFormatterShowsTargetArrow() throws {
    var unexpectedItem = item("beta", "Beta")
    unexpectedItem.collectionRole = .unexpectedlyPresent
    unexpectedItem.unexpectedTargetLabels = ["M1 D2", "M1 D3"]
    let configuration = DesktopConfiguration(id: UUID(), name: "Current", assignments: ["m1": 1])
    let status = SwitcherUnexpectedPlacementFormatter.status(
        for: unexpectedItem,
        configuration: configuration,
        baseStatus: SwitcherAppPlacementStatus(
            isMisplaced: false,
            note: "M1 D1",
            detail: "Beta is on M1 D1."
        )
    )

    try expect(status.note == "M1 D1\n→ M1 D2 +1", "unexpected placement should show a compact destination arrow")
    try expect(status.detail.contains("M1 D2, M1 D3"), "unexpected placement tooltip should include every assigned destination")
}

func testSearchOnlyRemotePlacementWarnsAboutCollectionSwitch() throws {
    let currentConfiguration = DesktopConfiguration(id: UUID(), name: "Current", assignments: [:])
    var searchOnly = item("terminal", "Terminal")
    searchOnly.collectionRole = .searchOnly
    searchOnly.searchTargetConfigurationID = UUID()

    let status = SwitcherUnexpectedPlacementFormatter.status(
        for: searchOnly,
        configuration: currentConfiguration,
        baseStatus: SwitcherAppPlacementStatus(
            isMisplaced: true,
            note: "M2 D4",
            detail: "Terminal is on M2 D4."
        ),
        targetConfigurationName: "Work"
    )

    try expect(status.isMisplaced, "a remote Search Only result should use the red collection-switch warning")
    try expect(status.note == "Switch to\nWork", "the warning should name the collection that will be activated")
    try expect(status.detail.contains("switch the full collection"), "the warning should explain the activation behavior")
}

func testSearchResultFromAnotherCollectionNamesItsCollection() throws {
    let work = DesktopConfiguration(id: UUID(), name: "Work", assignments: ["m1": 1])
    let study = DesktopConfiguration(id: UUID(), name: "Study", assignments: ["m1": 2])
    let rows = [
        SwitcherCollectionRow(configurationIndex: 0, configuration: work, items: []),
        SwitcherCollectionRow(configurationIndex: 1, configuration: study, items: [item("firefox", "Firefox")])
    ]
    let remote = SwitcherSearchEngine.additionalItems(from: rows, excluding: work.id)
    try expect(remote.map(\.searchTargetConfigurationID) == [study.id], "remote results should remember their collection")

    let status = SwitcherUnexpectedPlacementFormatter.status(
        for: remote[0],
        configuration: work,
        baseStatus: SwitcherAppPlacementStatus(isMisplaced: false, note: "M1 D2", detail: "Firefox is on M1 D2."),
        targetConfigurationName: study.name
    )
    try expect(status.note == "Switch to\nStudy", "a remote result should name the collection it leads to")
    try expect(!status.note.contains("→"), "a correctly placed app must not be reported as misplaced")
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

func testSwitcherWindowInfoIndexAndIdentityIndex() throws {
    let windows: [[String: Any]] = [
        [
            kCGWindowNumber as String: NSNumber(value: 101),
            kCGWindowLayer as String: NSNumber(value: 0),
            kCGWindowOwnerPID as String: NSNumber(value: 42),
            kCGWindowAlpha as String: NSNumber(value: 1.0),
            kCGWindowBounds as String: ["Width": 800.0, "Height": 600.0]
        ],
        [
            kCGWindowNumber as String: NSNumber(value: 101),
            kCGWindowLayer as String: NSNumber(value: 0),
            kCGWindowOwnerPID as String: NSNumber(value: 42),
            kCGWindowAlpha as String: NSNumber(value: 1.0),
            kCGWindowBounds as String: ["Width": 800.0, "Height": 600.0]
        ],
        [
            kCGWindowNumber as String: NSNumber(value: 102),
            kCGWindowLayer as String: NSNumber(value: 0),
            kCGWindowOwnerPID as String: NSNumber(value: 42),
            kCGWindowAlpha as String: NSNumber(value: 0.01),
            kCGWindowBounds as String: ["Width": 800.0, "Height": 600.0]
        ],
        [
            kCGWindowNumber as String: NSNumber(value: 201),
            kCGWindowLayer as String: NSNumber(value: 0),
            kCGWindowOwnerPID as String: NSNumber(value: 99),
            kCGWindowAlpha as String: NSNumber(value: 1.0),
            kCGWindowBounds as String: ["Width": 400.0, "Height": 300.0]
        ]
    ]
    let indexed = SwitcherWindowInfoIndex.windowIDsByProcessID(from: windows)
    try expect(indexed[42] == [101], "window indexer should deduplicate and skip invisible windows")
    try expect(indexed[99] == [201], "window indexer should group valid windows by owner PID")

    try expect(SwitcherIdentityQuery.isAppBundlePath("/Applications/Firefox.app"), "standard .app path should match")
    try expect(SwitcherIdentityQuery.isAppBundlePath("/Applications/Firefox.APP/"), "trailing slash & case-insensitive .APP should match")
    try expect(!SwitcherIdentityQuery.isAppBundlePath("org.mozilla.firefox"), "bundle ID should not match .app path")
    try expect(!SwitcherIdentityQuery.isAppBundlePath("/.app"), "bare /.app without name should not match")

    let candidates = [
        (id: "app-1", aliases: Set(["a1", "shared"])),
        (id: "app-2", aliases: Set(["a2", "shared"]))
    ]
    let identityIndex = SwitcherIdentityIndex(candidates: candidates, id: \.id, aliases: \.aliases)
    try expect(
        identityIndex.uniqueMatch(for: SwitcherIdentityQuery(directIdentifiers: ["app-1"], aliasIdentifiers: []))?.id == "app-1",
        "direct match should resolve in O(1)"
    )
    try expect(
        identityIndex.uniqueMatch(for: SwitcherIdentityQuery(directIdentifiers: ["missing"], aliasIdentifiers: ["a2"]))?.id == "app-2",
        "unique alias match should resolve"
    )
    try expect(
        identityIndex.uniqueMatch(for: SwitcherIdentityQuery(directIdentifiers: ["missing"], aliasIdentifiers: ["shared"])) == nil,
        "ambiguous alias match should return nil"
    )
}

func testSwitcherPlacementTileUsesShortCodesAndTooltipUsesNames() throws {
    let home = SwitcherSpaceLocation(
        displayIndex: 0,
        desktopNumber: 1,
        spaceID: 10,
        label: WorkspaceNameFormatter.locationCode(displayIndex: 0, desktopNumber: 1),
        detailLabel: "M1 - Built-in Display D1 - Coding"
    )
    let other = SwitcherSpaceLocation(
        displayIndex: 1,
        desktopNumber: 4,
        spaceID: 20,
        label: WorkspaceNameFormatter.locationCode(displayIndex: 1, desktopNumber: 4),
        detailLabel: "M2 - Studio Display D4"
    )
    let locations: [SpaceID: SwitcherSpaceLocation] = [10: home, 20: other]
    let status = SwitcherPlacementStatusFormatter { locations[$0] }.status(
        appName: "Code",
        placements: [placement(windowID: 1, spaceIDs: [20], suggestedTargetSpaceID: 10)],
        expectedSpaceIDs: [10]
    )

    try expect(status.note == "M2 D4\n→ M1 D1", "tiles should show short codes that never truncate")
    try expect(status.detail.contains("M2 - Studio Display D4"), "tooltips should name the current desktop in full")
    try expect(
        status.detail.contains("Move a window to M1 - Built-in Display D1 - Coding"),
        "tooltips should name the suggested desktop in full"
    )
    try expect(status.accessibilityNote == "M2 D4, belongs on M1 D1", "spoken notes should not contain symbols")
}
