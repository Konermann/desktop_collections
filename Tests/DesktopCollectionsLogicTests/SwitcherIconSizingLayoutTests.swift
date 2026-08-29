import AppKit
import Foundation

func testSwitcherLayoutScalesUpWithoutWrapping() throws {
    let row = layoutRow(itemCount: 3, name: "Current")
    let engine = SwitcherLayoutEngine(
        visibleFrame: NSRect(x: 0, y: 0, width: 1600, height: 1000),
        displayedRows: [SwitcherLayoutRow(row: row, role: "current")],
        selectedRowID: row.configuration.id,
        orderedDisplayIDs: ["m1"]
    )

    let metrics = engine.metrics()

    try expect(metrics.currentAppearance.imageSize > 64, "few apps should allow current row icons to grow")
    try expect(metrics.currentAppearance.imageSize <= 128.01, "current row icons should stay within the default 2x cap")
    try expect(metrics.iconColumns >= 3, "scaling should preserve the base one-row column count")
    try expect(metrics.panelWidth <= 1520, "panel should fit within visible width minus margin")
}

func testSwitcherLayoutCanKeepFixedIconSizes() throws {
    let row = layoutRow(itemCount: 3, name: "Current")
    let engine = SwitcherLayoutEngine(
        visibleFrame: NSRect(x: 0, y: 0, width: 1600, height: 1000),
        displayedRows: [SwitcherLayoutRow(row: row, role: "current")],
        selectedRowID: row.configuration.id,
        orderedDisplayIDs: ["m1"],
        fitsIconSizesToAvailableSpace: false
    )

    let metrics = engine.metrics()

    try expect(
        abs(metrics.currentAppearance.imageSize - 64) < 0.01,
        "disabled dynamic sizing should keep the selected row at its base icon size"
    )
    try expect(metrics.iconColumns >= 3, "fixed sizing should retain normal wrapping behavior")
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

    try expect(abs(metrics.currentAppearance.imageSize - 64) < 0.01, "narrow layouts should stay at base scale before wrapping")
    try expect(metrics.iconColumns >= 1, "narrow layouts should still expose at least one column")
    try expect(metrics.panelWidth <= 340.01, "panel should fit within the narrow visible width margin")
    try expect(metrics.panelHeight <= 180.01, "panel should fit within the constrained visible height margin")
}

func testSwitcherDesktopTextIncludesDesktopNames() throws {
    let configuration = DesktopConfiguration(
        id: UUID(),
        name: "Work",
        assignments: ["m1": 1, "m2": 4]
    )
    let text = SwitcherLayoutEngine.desktopText(
        for: configuration,
        orderedDisplayIDs: ["m1", "m2"],
        desktopNames: ["1": "Mail", "4": "Coding"]
    )
    try expect(text == "D1 - Mail D4 - Coding", "switcher titles should include desktop names")
}

func testSwitcherLayoutUsesConfiguredFitRange() throws {
    let row = layoutRow(itemCount: 2, name: "Current")
    let engine = SwitcherLayoutEngine(
        visibleFrame: NSRect(x: 0, y: 0, width: 1600, height: 1000),
        displayedRows: [SwitcherLayoutRow(row: row, role: "current")],
        selectedRowID: row.configuration.id,
        orderedDisplayIDs: ["m1"],
        fitToSpaceIconSizeRange: SwitcherIconSizeRange(minimum: 0.75, maximum: 1.25)
    )

    let metrics = engine.metrics()

    try expect(metrics.currentAppearance.imageSize <= 80.01, "fit-to-space sizing should honor its configured maximum")
    try expect(metrics.currentAppearance.imageSize > 64, "wide layouts should still grow within the configured range")
}

func testSwitcherLayoutExpandsTilesForLargeUsageIcons() throws {
    let appearance = SwitcherLayoutEngine.rowAppearance(
        isCurrent: true,
        maximumIconScale: 3
    )

    try expect(appearance.imageSize == 64, "usage sizing should preserve the real 64-point base icon size")
    try expect(
        appearance.itemSize.width >= appearance.imageSize * 3,
        "3x usage icons should receive enough tile width to avoid overlapping neighbors"
    )
    try expect(
        appearance.itemSize.height >= appearance.imageSize * 3,
        "3x usage icons should receive enough tile height to avoid overlapping adjacent rows"
    )
}
