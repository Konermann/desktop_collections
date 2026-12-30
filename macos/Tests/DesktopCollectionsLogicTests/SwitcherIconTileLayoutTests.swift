import AppKit
import Foundation
import IOSurface

func testSwitcherTileContentStaysInsideTile() throws {
    let notes = ["", "Running", "Desktop 2", "Switch to International Projects"]
    for (isCurrent, scale) in [(true, 0.5), (true, 1), (true, 2), (false, 1)] {
        let appearance = SwitcherLayoutEngine.rowAppearance(isCurrent: isCurrent, scale: scale)
        for iconScale in [0.7, 1, 1.3] {
            for note in notes {
                let tile = makeTile(appearance: appearance, iconScale: iconScale, note: note)
                let context = "current=\(isCurrent) scale=\(scale) icon=\(iconScale) note=\(note.debugDescription)"
                let content = tile.subviews.filter { !$0.isHidden && !$0.frame.isEmpty }
                try expect(!content.isEmpty, "tile should lay out content: \(context)")
                for view in content {
                    try expect(
                        tile.bounds.contains(view.frame),
                        "\(type(of: view)) should stay inside the tile: \(context)"
                    )
                }
                let icon = tile.imageLayer.frame
                try expect(tile.bounds.contains(icon), "the icon should stay inside the tile: \(context)")
                try expect(icon.height > 12, "the icon should stay recognizable: \(context)")
            }
        }
    }
}

func testSmallTilesHoldTheirContent() throws {
    for (count, room) in [(4, NSSize(width: 772, height: 230)), (8, NSSize(width: 772, height: 230)), (6, NSSize(width: 552, height: 163))] {
        let rows = [layoutRow(itemCount: 3, name: "Study"), layoutRow(itemCount: count, name: "Work")]
        let engine = SwitcherLayoutEngine(
            visibleFrame: NSRect(x: 0, y: 0, width: 1512, height: 944),
            displayedRows: rows.map { SwitcherLayoutRow(row: $0, role: "") },
            selectedRowID: rows[1].configuration.id
        )
        let metrics = engine.smallMetrics(in: room)
        for appearance in [metrics.currentAppearance, metrics.neighborAppearance] {
            for iconScale in [0.7, 1, 1.3] {
                let tile = makeTile(appearance: appearance, iconScale: iconScale, note: "Switch to International Projects")
                let context = "\(count) apps, names: \(appearance.hasLabels), icon: \(iconScale)"
                for view in tile.subviews where !view.isHidden && !view.frame.isEmpty {
                    try expect(tile.bounds.contains(view.frame), "\(type(of: view)) should stay inside the tile: \(context)")
                }
                try expect(tile.bounds.contains(tile.imageLayer.frame), "the icon should stay inside the tile: \(context)")
                try expect(
                    abs(tile.imageLayer.frame.width - appearance.imageSize * iconScale) <= 1, "the text should not take from the icon: \(context)"
                )
                // Besides the number of the app.
                let shown = texts(in: tile).filter { !$0.isHidden && !$0.frame.isEmpty && $0.content.text != "1" }
                try expect(shown.count == (appearance.hasLabels ? 2 : 0), "the name and the note should both be there or not: \(context)")
            }
        }
    }
}

func testLongNotesContinueOnASecondLine() throws {
    let appearance = SwitcherLayoutEngine.rowAppearance(isCurrent: true)
    let lineHeight = appearance.lineHeight(.systemFont(ofSize: appearance.placementFontSize, weight: .semibold))
    for (note, lineCount) in [
        ("In Study", 1), ("From Personal", 1), ("Desktops 1 and 7", 1), ("Desktops 1, 4 and 7", 1),
        ("Switch to Personal", 1), ("In International Projects, Study", 2),
        // A single word cannot continue anywhere.
        ("Unternehmenskommunikation", 1)
    ] {
        let tile = makeTile(appearance: appearance, iconScale: 1, note: note)
        let shown = try require(texts(in: tile).first { $0.content.text == note }, "the tile should show \(note)")
        try expect(
            Int((shown.frame.height / lineHeight).rounded()) == lineCount && shown.content.lineCount == lineCount,
            "\(note) should need \(lineCount) lines, but has \(shown.frame.height) points"
        )
        if lineCount > 1 {
            let label = NSTextField(wrappingLabelWithString: note)
            label.font = shown.content.font
            let needed = try require(label.cell, "a label has a cell").cellSize(forBounds: NSRect(
                x: 0, y: 0, width: shown.frame.width, height: 1000
            ))
            try expect(needed.height <= shown.frame.height, "both lines of \(note) should be visible")
        }
    }
}

func testSmallRowsShowOnlyNames() throws {
    let appearance = SwitcherLayoutEngine.rowAppearance(isCurrent: false)
    let tile = makeTile(appearance: appearance, iconScale: 1.3, note: "In Study")
    let shown = texts(in: tile).filter { !$0.isHidden && !$0.frame.isEmpty && $0.content.text != "1" }
    try expect(shown.map(\.content.text) == ["Browser"], "a second line would be too small to read")
    try expect(tile.imageLayer.frame.height == (appearance.imageSize * 1.3).rounded(), "the name should not take from the icon")
}

func testLongNamesGetALittleSmaller() throws {
    let appearance = SwitcherLayoutEngine.rowAppearance(isCurrent: false)
    let width = min(appearance.itemSize.width - 4, appearance.appNameLabelWidth)
    func size(_ name: String) -> CGFloat {
        appearance.nameFont(for: name, width: width).pointSize
    }
    try expect(size("Calculator") == 9.5, "a short name should be easy to read")
    try expect(size("Google Chrome") < 9.5 && size("Google Chrome") >= 8, "a long one should get smaller, not be cut")
    try expect(size("Presentation Assistant") == 8, "nobody could read it any smaller")
    var small = appearance
    small.isSmall = true
    try expect(small.nameFont(for: "Google Chrome", width: width).pointSize == 9.5, "names in the settings are small already")
}

func testSwitcherTileShowsNoteThatArrivesLater() throws {
    let appearance = SwitcherLayoutEngine.rowAppearance(isCurrent: true)
    let tile = makeTile(appearance: appearance, iconScale: 1, note: "")
    tile.configure(tileConfiguration(appearance: appearance, iconScale: 1, note: "Desktop 2"))
    tile.applyLayoutIfNeeded()

    try expect(
        (texts(in: tile).first { $0.content.text == "Desktop 2" }?.frame.height ?? 0) > 0,
        "a placement note that resolves after the first render should become visible"
    )
}

func testNumbersFollowTheLookOfTheSwitcher() throws {
    let appearance = SwitcherLayoutEngine.rowAppearance(isCurrent: true)
    let tile = makeTile(appearance: appearance, iconScale: 1, note: "")
    let number = try require(texts(in: tile).first { $0.content.text == "1" }, "the tile should show its number")
    for (look, brightness) in [(NSAppearance.Name.darkAqua, 1), (.aqua, 0)] as [(NSAppearance.Name, CGFloat)] {
        // macOS can change the look while the switcher is open.
        var shown: CGFloat?
        NSAppearance(named: look)?.performAsCurrentDrawingAppearance {
            shown = number.content.color.usingColorSpace(.deviceRGB)?.brightnessComponent
        }
        try expect(shown == brightness, "the number should be readable: \(look.rawValue)")
    }
}

func testSwitcherTileShowsTheIconOfItsApp() throws {
    let appearance = SwitcherLayoutEngine.rowAppearance(isCurrent: true, scale: 3)
    let tile = makeTile(appearance: appearance, iconScale: 1, note: "")
    try expect(tile.imageLayer.contents == nil, "a tile without an icon should stay empty")

    func picture() throws -> IOSurface {
        try require(tile.imageLayer.contents as? IOSurface, "nobody should have to wait for a picture")
    }
    var pictures: [IOSurface] = []
    for color in [NSColor.red, .blue] {
        let icon = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            color.setFill()
            rect.fill()
            return true
        }
        // Tiles are reused for other apps.
        tile.configure(tileConfiguration(appearance: appearance, iconScale: 1, note: "", image: icon))
        tile.applyLayoutIfNeeded()
        let pixels = tile.imageLayer.frame.width * 2
        try expect(try CGFloat(picture().width) < pixels, "a large icon takes too long to wait for it")
        let deadline = Date().addingTimeInterval(3)
        while try CGFloat(picture().width) < pixels, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        try expect(try CGFloat(picture().width) >= pixels, "the icon should soon have enough pixels for the display")
        pictures.append(try picture())
    }
    try expect(pictures[0] !== pictures[1], "a reused tile should show the icon of its new app")
}

func testIconSizePreviewIsAsLargeAsTheSwitcher() throws {
    for scale in [0.5, 0.8, 1, 1.45, 2, 3] {
        for range in [SwitcherIconSizeRange.defaultUsage, SwitcherIconSizeRange(minimum: 0.1, maximum: 3)] {
            let appearance = SwitcherLayoutEngine.rowAppearance(
                isCurrent: true,
                scale: scale,
                maximumIconScale: range.maximum
            )
            let preview = SwitcherIconSizePreview(appearance: appearance, usageRange: range, place: nil)
            for (iconScale, size) in [
                (range.minimum, preview.rarelyUsed), (1, preview.normal), (range.maximum, preview.oftenUsed)
            ] {
                let icon = makeTile(appearance: appearance, iconScale: iconScale, note: "Desktop 2").imageLayer.frame
                try expect(
                    abs(icon.height - size) < 0.01,
                    "the settings show \(size) points, but the switcher \(icon.height): scale=\(scale) icon=\(iconScale)"
                )
            }
        }
    }
    let appearance = SwitcherLayoutEngine.rowAppearance(isCurrent: true)
    let equal = SwitcherIconSizePreview(appearance: appearance, usageRange: nil, place: nil)
    try expect(equal.rarelyUsed == 64 && equal.oftenUsed == 64, "without the setting all icons are equally large")
}

private func texts(in tile: SwitcherIconView) -> [SwitcherText] {
    tile.subviews.compactMap { $0 as? SwitcherText }
}

private func makeTile(
    appearance: SwitcherRowAppearance,
    iconScale: CGFloat,
    note: String
) -> SwitcherIconView {
    let tile = SwitcherIconView(frame: NSRect(origin: .zero, size: appearance.itemSize))
    tile.configure(tileConfiguration(appearance: appearance, iconScale: iconScale, note: note))
    tile.applyLayoutIfNeeded()
    return tile
}

private func tileConfiguration(
    appearance: SwitcherRowAppearance,
    iconScale: CGFloat,
    note: String,
    image: NSImage? = nil
) -> SwitcherIconTileConfiguration {
    SwitcherIconTileConfiguration(
        name: "Browser",
        image: image,
        imageAlpha: 1,
        imageSize: appearance.imageSize * iconScale,
        note: note,
        noteFont: .systemFont(ofSize: appearance.placementFontSize, weight: .semibold),
        mark: .red,
        badgeText: "1",
        badgeFont: .monospacedDigitSystemFont(ofSize: 9, weight: .semibold),
        tileAlpha: 1,
        isSelected: false,
        toolTip: { "" },
        accessibilityLabel: { "Browser" },
        appearance: appearance,
        onClick: nil,
        onHover: nil,
        onMouseMoved: nil
    )
}
