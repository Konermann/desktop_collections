import AppKit
import CoreGraphics
import Foundation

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
