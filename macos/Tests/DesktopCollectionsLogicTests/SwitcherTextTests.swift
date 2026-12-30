import AppKit
import CoreImage
import IOSurface

func testEqualTextsAreOnlyDrawnOnce() throws {
    let dark = try require(NSAppearance(named: .darkAqua), "macOS has a dark look")
    let light = try require(NSAppearance(named: .aqua), "macOS has a light look")
    let name = SwitcherText.Content(text: "Browser")
    let first = makeText(name, dark)
    let picture = try shownPicture(first)
    try expect(try shownPicture(makeText(name, dark)) === picture, "another tile should use the same picture")

    // Moving a tile leaves it alone, and so do rounding errors.
    first.frame = NSRect(x: 40, y: 12, width: 80.000_000_1, height: 15.999_999_9)
    first.updateLayer()
    try expect(try shownPicture(first) === picture, "a moved text should not be drawn again")

    var others: [SwitcherText.Content] = []
    for change in [
        { $0.text = "Editor" }, { $0.color = .systemRed }, { $0.font = .systemFont(ofSize: 13) },
        { $0.alignment = .right }, { $0.pixelsPerPoint = 1 }
    ] as [(inout SwitcherText.Content) -> Void] {
        var other = name
        change(&other)
        others.append(other)
    }
    for other in others {
        try expect(try shownPicture(makeText(other, dark)) !== picture, "\(other) should look different")
    }
    try expect(try shownPicture(makeText(name, light)) !== picture, "names are dark in light mode")
    first.content.text = "Editor"
    first.updateLayer()
    try expect(try shownPicture(first) !== picture, "a tile that shows another app needs its name")
    first.content.text = ""
    first.updateLayer()
    try expect(first.layer?.contents == nil, "without a text, the old one should disappear")
}

func testTextsHaveTheColorsAndSizeOfTheDisplay() throws {
    for (look, isBright) in [(NSAppearance.Name.darkAqua, true), (.aqua, false)] {
        let appearance = try require(NSAppearance(named: look), "macOS has both looks")
        for pixelsPerPoint in [0.7, 1, 2, 3] as [CGFloat] {
            let content = SwitcherText.Content(text: "Browser", pixelsPerPoint: pixelsPerPoint)
            let picture = try shownPicture(makeText(content, appearance))
            try expect(
                picture.width == Int((80 * pixelsPerPoint).rounded()) && picture.height == Int((16 * pixelsPerPoint).rounded()),
                "a name needs one pixel for each of the display, but has \(picture.width) x \(picture.height)"
            )
            let bitmap = try pixels(of: picture)
            var strongest: NSColor?
            for x in 0..<picture.width {
                for y in 0..<picture.height {
                    if let color = bitmap.colorAt(x: x, y: y), color.alphaComponent > strongest?.alphaComponent ?? 0.2 {
                        strongest = color
                    }
                }
            }
            let ink = try require(strongest?.usingColorSpace(.deviceRGB), "the name should be visible")
            try expect((ink.brightnessComponent > 0.5) == isBright, "a name should stand out: \(look.rawValue), \(ink)")
        }
    }
}

func testTextsMixWithThePanelLikeLabels() throws {
    let label = NSTextField(labelWithString: "Browser")
    for look in [NSAppearance.Name.vibrantDark, .vibrantLight, .darkAqua] {
        let appearance = try require(NSAppearance(named: look), "macOS has this look")
        label.appearance = appearance
        for color in [NSColor.labelColor, .secondaryLabelColor, .systemRed] {
            label.textColor = color
            for _ in 0..<2 {
                try expect(
                    makeText(SwitcherText.Content(color: color), appearance).allowsVibrancy == label.allowsVibrancy,
                    "\(color) should look like in any other label: \(look.rawValue)"
                )
            }
        }
    }
}

private func makeText(_ content: SwitcherText.Content, _ appearance: NSAppearance) -> SwitcherText {
    let text = SwitcherText(frame: NSRect(x: 0, y: 0, width: 80, height: 16))
    text.appearance = appearance
    text.content = content
    text.updateLayer()
    return text
}

private func shownPicture(_ text: SwitcherText) throws -> IOSurface {
    try require(text.layer?.contents as? IOSurface, "\(text.content.text) should be visible")
}

private func pixels(of picture: IOSurface) throws -> NSBitmapImageRep {
    let image = CIContext().createCGImage(CIImage(ioSurface: picture), from: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
    return NSBitmapImageRep(cgImage: try require(image, "the picture should be readable"))
}
