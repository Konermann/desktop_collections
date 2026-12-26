import AppKit
import Foundation

func testSwitcherTileContentStaysInsideTile() throws {
    let notes = ["", "Running", "M1 D2", "M1 D2\n→ M1 D1"]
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

func testSwitcherTileShowsNoteThatArrivesLater() throws {
    let appearance = SwitcherLayoutEngine.rowAppearance(isCurrent: true)
    let tile = makeTile(appearance: appearance, iconScale: 1, note: "")
    tile.configure(tileConfiguration(appearance: appearance, iconScale: 1, note: "M1 D2"))
    tile.applyLayoutIfNeeded()

    let label = tile.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == "M1 D2" }
    try expect(
        (label?.frame.height ?? 0) > 0,
        "a placement note that resolves after the first render should become visible"
    )
}

func testSwitcherTileShowsTheIconOfItsApp() throws {
    let appearance = SwitcherLayoutEngine.rowAppearance(isCurrent: true)
    let tile = makeTile(appearance: appearance, iconScale: 1, note: "")
    try expect(tile.imageLayer.contents == nil, "a tile without an icon should stay empty")

    var pictures: [ObjectIdentifier] = []
    for color in [NSColor.red, .blue] {
        let icon = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            color.setFill()
            rect.fill()
            return true
        }
        // Tiles are reused for other apps.
        tile.configure(tileConfiguration(appearance: appearance, iconScale: 1, note: "", image: icon))
        tile.applyLayoutIfNeeded()
        let picture = try require(tile.imageLayer.contents as AnyObject?, "expected a picture") as! CGImage
        try expect(
            CGFloat(picture.width) == tile.imageLayer.frame.width * tile.imageLayer.contentsScale,
            "the icon should be drawn for the resolution of the display"
        )
        pictures.append(ObjectIdentifier(picture))
    }
    try expect(pictures[0] != pictures[1], "a reused tile should show the icon of its new app")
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
                let icon = makeTile(appearance: appearance, iconScale: iconScale, note: "M1 D2").imageLayer.frame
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
        placementNote: note,
        placementFont: .systemFont(ofSize: appearance.placementFontSize, weight: .semibold),
        placementColor: .systemRed,
        placementMaxLines: note.contains("\n") ? 2 : 1,
        badgeText: "1",
        badgeFont: .monospacedDigitSystemFont(ofSize: 9, weight: .semibold),
        tileAlpha: 1,
        isSelected: false,
        isMisplaced: note.contains("\n"),
        showsGreenAccent: false,
        showsEverywhereOpenWindowAccent: false,
        toolTip: "",
        accessibilityLabel: "Browser",
        appearance: appearance,
        onClick: nil,
        onHover: nil,
        onMouseMoved: nil
    )
}
