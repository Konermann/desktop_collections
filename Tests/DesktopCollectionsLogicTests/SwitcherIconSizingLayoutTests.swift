import AppKit
import Foundation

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
