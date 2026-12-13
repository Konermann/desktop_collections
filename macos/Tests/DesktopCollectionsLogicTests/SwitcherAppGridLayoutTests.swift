import AppKit

func testSwitcherSettingsGridWrapsDeterministically() throws {
    let layout = SwitcherAppGridLayout()
    let exactTwoColumnWidth = layout.itemSize.width * 2 + layout.spacing
    try expect(layout.columnCount(for: exactTwoColumnWidth) == 2, "an exact fit should not create an extra row")
    try expect(layout.columnCount(for: exactTwoColumnWidth - 0.1) == 1, "fractionally narrow widths should wrap deterministically")
    try expect(
        layout.height(itemCount: 3, width: exactTwoColumnWidth) == layout.itemSize.height * 2 + layout.spacing,
        "grid height should reserve both rows"
    )
}

func testSwitcherSettingsGridHitsEveryRow() throws {
    let layout = SwitcherAppGridLayout()
    let width = layout.itemSize.width * 2 + layout.spacing
    for index in 0..<6 {
        let frame = layout.itemFrame(at: index, width: width)
        let point = NSPoint(x: frame.midX, y: frame.midY)
        try expect(
            layout.itemIndex(at: point, itemCount: 6, width: width) == index,
            "hit testing should resolve item \(index) in every row"
        )
    }
}
