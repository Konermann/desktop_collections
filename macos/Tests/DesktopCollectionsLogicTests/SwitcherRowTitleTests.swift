import AppKit
import IOSurface

func testTitlesNameTheCollectionItsDesktopsAndTheSearch() throws {
    var title = SwitcherRowTitle(number: 1, name: "Work", desktops: "Desktops 1 and 4")
    let badge = "\u{FFFC}"
    let font = NSFont.systemFont(ofSize: 15, weight: .semibold)
    try expect(title.text(font: font).string == "\(badge)  Work   Desktops 1 and 4", "the badge comes first")
    try expect(title.words == "Work, collection 1, Desktops 1 and 4", "VoiceOver cannot read a badge")
    title.end = .search("fi")
    try expect(title.text(font: font).string.hasSuffix("4  Search: fi"), "the user should see what they type")
    try expect(title.words.hasSuffix("Search: fi"), "and hear it")
    let unsorted = SwitcherRowTitle(name: "Not sorted yet", end: .arrow)
    try expect(unsorted.text(font: font).string == "Not sorted yet ›" && unsorted.words == "Not sorted yet", "it has no number")
}

func testNumbersAreGrayAndReadable() throws {
    for (look, isDark) in [(NSAppearance.Name.darkAqua, true), (.aqua, false)] {
        for (size, number) in [(9, 1), (12, 3), (15, 8), (30, 12)] as [(CGFloat, Int)] {
            let font = NSFont.systemFont(ofSize: size, weight: .medium)
            let text = SwitcherRowTitle(number: number, name: "").text(font: font)
            try expect(text.size().height <= ceil(font.ascender - font.descender + 1), "\(size) points: it should fit into the title")
            let picture = try picture(of: text, look)
            var fill = 0, digits = 0
            for x in 0..<picture.pixelsWide {
                for y in 0..<picture.pixelsHigh {
                    guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.05 else {
                        continue
                    }
                    let parts = [color.redComponent, color.greenComponent, color.blueComponent]
                    let difference = (parts.max() ?? 0) - (parts.min() ?? 0)
                    try expect(difference < 0.02 || color.alphaComponent < 0.1, "\(number) should have no color: \(color)")
                    if color.alphaComponent > 0.6 {
                        try expect((parts[0] > 0.5) == isDark, "\(number) should stand out: \(look.rawValue)")
                        digits += 1
                    } else if color.alphaComponent < 0.3 {
                        fill += 1
                    }
                }
            }
            try expect(
                fill > 100 && digits > 100, "a number in a box: \(look.rawValue), \(size) points, \(fill) and \(digits) pixels"
            )
        }
    }
}

func testTextsThatFitShowAllTheirLetters() throws {
    let pictures = SwitcherTextPictures()
    let look = try require(NSAppearance(named: .darkAqua), "every Mac has it")
    func ink(_ content: SwitcherText.Content, _ width: CGFloat) throws -> Int {
        let size = NSSize(width: width, height: 40)
        let picture = try require(pictures.picture(of: content, size: size, appearance: look), "there should be a picture")
        picture.lock(options: .readOnly, seed: nil)
        defer { picture.unlock(options: .readOnly, seed: nil) }
        let bytes = picture.baseAddress.assumingMemoryBound(to: UInt8.self)
        let pixels = (0..<picture.height).flatMap { y in (0..<picture.width).map { y * picture.bytesPerRow + $0 * 4 } }
        return pixels.reduce(0) { $0 + Int(bytes[$1 + 3]) }
    }
    for size in [8, 9.5, 12, 22] as [CGFloat] {
        let font = NSFont.systemFont(ofSize: size, weight: .medium)
        for name in ["Personal", "Quick Access", "Activity Monitor"] {
            let title = SwitcherRowTitle(number: 3, name: name, desktops: "Desktop 2")
            for (content, width) in [
                (SwitcherText.Content(text: name, font: font), pictures.width(of: name, font)),
                (SwitcherText.Content(title: title, font: font), pictures.width(of: title, font))
            ] {
                let everything = try ink(content, width + 60)
                let difference = try abs(ink(content, width) - everything)
                try expect(difference < everything / 50, "\(name) is cut at \(size) points: \(content.title?.words ?? "a name")")
            }
        }
    }
}

private func picture(of text: NSAttributedString, _ look: NSAppearance.Name) throws -> NSBitmapImageRep {
    let field = NSTextField(labelWithAttributedString: text)
    field.appearance = NSAppearance(named: look)
    field.sizeToFit()
    // Larger than on a display, so that thin lines have pixels of their own.
    let picture = try require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(field.bounds.width) * 6, pixelsHigh: Int(field.bounds.height) * 6, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), "a title should have a size")
    picture.size = field.bounds.size
    field.cacheDisplay(in: field.bounds, to: picture)
    return picture
}
