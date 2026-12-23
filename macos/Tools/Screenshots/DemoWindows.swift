import AppKit

/// Simplified app windows with invented content. Which windows a desktop shows follows from
/// `DemoStory`, so scenes and switcher always tell the same story.
struct DemoWindow {
    var app: String
    /// Position as a fraction of the visible frame.
    var placement: NSRect
    var background: NSColor
    var content: (NSRect) -> Void

    func draw(in visibleFrame: NSRect) {
        let frame = NSRect(
            x: visibleFrame.minX + visibleFrame.width * placement.minX,
            y: visibleFrame.minY + visibleFrame.height * placement.minY,
            width: visibleFrame.width * placement.width,
            height: visibleFrame.height * placement.height
        ).integral
        drawShadow(under: frame, radius: 12, blur: 46, offset: 18, alpha: 0.5)
        withClip(frame, radius: 12) {
            fill(frame, background)
            content(frame)
            for (index, color) in [0xff5f57, 0xfebc2e, 0x28c840].enumerated() {
                fill(
                    NSRect(x: frame.minX + 16 + CGFloat(index) * 20, y: frame.minY + 14, width: 12, height: 12),
                    NSColor(hex: UInt32(color)),
                    radius: 6
                )
            }
        }
        stroke(frame, NSColor.white.withAlphaComponent(0.16), radius: 12)
    }
}

enum DemoWindows {
    private static let ink = NSColor(hex: 0xe9ebf2)
    private static let faint = NSColor(hex: 0x3b404d)
    private static let dim = NSColor(hex: 0x959db0)
    private static let surface = NSColor(hex: 0x272a33)

    /// Windows on one desktop, back to front.
    static func windows(display: DemoStory.Display, collection: DemoStory.Collection) -> [DemoWindow] {
        DemoStory.apps.reversed().compactMap { app in
            guard app.windows.contains(where: { $0.display == display && $0.collection == collection }) else {
                return nil
            }
            return window(for: app.name, collection: collection)
        }
    }

    private static func window(for app: String, collection: DemoStory.Collection) -> DemoWindow {
        func make(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ background: UInt32, _ content: @escaping (NSRect) -> Void) -> DemoWindow {
            DemoWindow(
                app: app,
                placement: NSRect(x: x, y: y, width: width, height: height),
                background: NSColor(hex: background),
                content: content
            )
        }
        return switch app {
        case "Google Chrome":
            make(0.09, 0.05, 0.56, 0.82, 0x181a20) {
                browser($0, tabs: ["Launch board", "Harbor Café"], address: "board.example/launch", bar: 0x2b2e37, page: board)
            }
        case "Firefox":
            make(0.04, 0.05, 0.64, 0.84, 0x181a20) {
                browser($0, tabs: ["Memory and learning", "Library"], address: "campus.example/psychology/week-8", bar: 0x2d2a3a, page: lecture)
            }
        case "Safari":
            make(0.16, 0.06, 0.66, 0.82, 0x181a20) {
                browser($0, tabs: ["Weekend in Lisbon"], address: "trips.example/lisbon", bar: 0x2f3036, page: trip)
            }
        case "VS Code": make(0.46, 0.13, 0.5, 0.8, 0x1b1e26, editor)
        case "WhatsApp": make(0.71, 0.3, 0.27, 0.64, 0x0e161b, chat)
        case "Finder": make(0.03, 0.42, 0.4, 0.52, 0x1f2128, files)
        case "Outlook": make(0.05, 0.05, 0.7, 0.86, 0x1b1d24, mail)
        case "Notes": make(0.64, 0.3, 0.32, 0.62, 0x1f1f21, collection == .work ? workNotes : studyNotes)
        case "Word": make(0.32, 0.05, 0.5, 0.86, 0x24262d, document)
        case "Preview": make(0.04, 0.1, 0.4, 0.8, 0x24262d, slides)
        case "Photos": make(0.05, 0.05, 0.72, 0.84, 0x1c1d22, photos)
        case "Music": make(0.56, 0.38, 0.4, 0.55, 0x231a26, music)
        default: fatalError("Draw a window for \(app) in DemoWindows.swift.")
        }
    }

    // MARK: - Browsers

    private static func browser(_ frame: NSRect, tabs: [String], address: String, bar: UInt32, page: (NSRect) -> Void) {
        fill(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 42), NSColor(hex: bar))
        for (index, title) in tabs.enumerated() {
            let tab = NSRect(x: frame.minX + 88 + CGFloat(index) * 206, y: frame.minY + 8, width: 198, height: 38)
            if index == 0 {
                fill(tab, surface, radius: 9)
            }
            fill(NSRect(x: tab.minX + 12, y: tab.minY + 10, width: 13, height: 13), NSColor(hex: index == 0 ? 0x4f7cf7 : 0xf2a33c), radius: 4)
            text(title, at: NSPoint(x: tab.minX + 33, y: tab.minY + 8), size: 12.5, weight: .medium, color: index == 0 ? ink : dim, maxWidth: 150)
        }
        let toolbar = NSRect(x: frame.minX, y: frame.minY + 42, width: frame.width, height: 40)
        fill(toolbar, surface)
        for (index, name) in ["chevron.left", "chevron.right", "arrow.clockwise"].enumerated() {
            symbol(name, center: NSPoint(x: toolbar.minX + 26 + CGFloat(index) * 30, y: toolbar.midY), size: 13, color: dim)
        }
        fill(NSRect(x: toolbar.minX + 112, y: toolbar.minY + 6, width: toolbar.width - 170, height: 28), NSColor(hex: 0x1a1c22), radius: 14)
        text(address, at: NSPoint(x: toolbar.minX + 130, y: toolbar.minY + 11), size: 13, color: ink)
        fill(NSRect(x: frame.minX, y: toolbar.maxY, width: frame.width, height: 1), faint)
        page(NSRect(x: frame.minX, y: toolbar.maxY + 1, width: frame.width, height: frame.maxY - toolbar.maxY - 1))
    }

    private static func board(_ page: NSRect) {
        fill(page, NSColor(hex: 0x181a20))
        text("Website launch", at: NSPoint(x: page.minX + 34, y: page.minY + 24), size: 25, weight: .bold, color: ink)
        let columns: [(title: String, color: UInt32, cards: [String])] = [
            ("To do", 0x8b93a5, ["Write opening hours", "Test on phones", "Pick a photo"]),
            ("In progress", 0x4f7cf7, ["Menu page", "Booking form"]),
            ("Done", 0x2fa56b, ["Logo", "Color palette", "Domain name"])
        ]
        let width = (page.width - 68 - 40) / 3
        for (index, column) in columns.enumerated() {
            let x = page.minX + 34 + CGFloat(index) * (width + 20)
            fill(NSRect(x: x, y: page.minY + 80, width: 9, height: 9), NSColor(hex: column.color), radius: 4.5)
            text(column.title, at: NSPoint(x: x + 17, y: page.minY + 75), size: 14, weight: .semibold, color: ink)
            for (row, card) in column.cards.enumerated() {
                let frame = NSRect(x: x, y: page.minY + 106 + CGFloat(row) * 98, width: width, height: 86)
                fill(frame, surface, radius: 10)
                stroke(frame, faint, radius: 10)
                text(card, at: NSPoint(x: frame.minX + 14, y: frame.minY + 13), size: 14, weight: .medium, color: ink, maxWidth: width - 28)
                textLines(in: NSRect(x: frame.minX + 14, y: frame.minY + 42, width: width - 28, height: 30), widths: [0.86, 0.52], color: faint)
            }
        }
    }

    private static func lecture(_ page: NSRect) {
        text("Week 8: Memory and learning", at: NSPoint(x: page.minX + 40, y: page.minY + 28), size: 26, weight: .bold, color: ink)
        let video = NSRect(x: page.minX + 40, y: page.minY + 78, width: page.width * 0.56, height: page.width * 0.315)
        fill(video, from: NSColor(hex: 0x0f3f3b), to: NSColor(hex: 0x2c9c84), radius: 12)
        symbol("play.circle.fill", center: NSPoint(x: video.midX, y: video.midY), size: 54, color: .white, badge: NSColor(hex: 0x1d6f60))
        let side = NSRect(x: video.maxX + 28, y: video.minY, width: page.maxX - video.maxX - 68, height: video.height)
        text("Reading list", at: side.origin, size: 15, weight: .semibold, color: ink)
        textLines(in: side.offsetBy(dx: 0, dy: 32), widths: [0.95, 0.7, 0.88, 0.6, 0.92, 0.74], height: 8, gap: 14, color: faint)
        textLines(
            in: NSRect(x: video.minX, y: video.maxY + 28, width: page.width - 80, height: 200),
            widths: [0.97, 0.92, 0.95, 0.6, 0.94, 0.9, 0.42], height: 8, gap: 13, color: faint
        )
    }

    private static func trip(_ page: NSRect) {
        let hero = NSRect(x: page.minX, y: page.minY, width: page.width, height: page.height * 0.42)
        fill(hero, from: NSColor(hex: 0xf7b267), to: NSColor(hex: 0xd1495b))
        text("Weekend in Lisbon", at: NSPoint(x: hero.minX + 40, y: hero.maxY - 70), size: 34, weight: .bold, color: .white)
        for (index, title) in ["Old town walk", "Tram 28", "Sunset by the river"].enumerated() {
            let width = (page.width - 80 - 40) / 3
            let card = NSRect(x: page.minX + 40 + CGFloat(index) * (width + 20), y: hero.maxY + 28, width: width, height: page.height * 0.44)
            fill(card, surface, radius: 12)
            fill(NSRect(x: card.minX, y: card.minY, width: width, height: card.height * 0.55), NSColor(hex: [0x3d7ea6, 0xf2c14e, 0x7a4069][index]), radius: 12)
            text(title, at: NSPoint(x: card.minX + 14, y: card.minY + card.height * 0.63), size: 15, weight: .semibold, color: ink)
        }
    }

    // MARK: - Work and study apps

    private static func editor(_ frame: NSRect) {
        fill(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 40), NSColor(hex: 0x14161c))
        text("booking.ts", at: NSPoint(x: frame.midX, y: frame.minY + 11), size: 13, weight: .medium, color: NSColor(hex: 0xc9d1e3), alignment: .center)
        let sidebar = NSRect(x: frame.minX, y: frame.minY + 40, width: 172, height: frame.height)
        fill(sidebar, NSColor(hex: 0x171a21))
        for (index, file) in ["src", "  booking.ts", "  menu.ts", "  hours.ts", "tests", "  booking.test.ts"].enumerated() {
            text(file, at: NSPoint(x: sidebar.minX + 18, y: sidebar.minY + 18 + CGFloat(index) * 25), size: 12.5, color: NSColor(hex: index == 1 ? 0xffffff : 0x8b95ab))
        }
        let code: [[(String, UInt32)]] = [
            [("export function ", 0xc792ea), ("book", 0x82aaff), ("(guest: Guest) {", 0xd6deeb)],
            [("  const ", 0xc792ea), ("table = ", 0xd6deeb), ("findTable", 0x82aaff), ("(guest.party)", 0xd6deeb)],
            [("  if ", 0xc792ea), ("(!table) {", 0xd6deeb)],
            [("    return ", 0xc792ea), ("waitlist", 0x82aaff), ("(guest)", 0xd6deeb)],
            [("  }", 0xd6deeb)],
            [("  return ", 0xc792ea), ("confirm", 0x82aaff), ("(guest, table)", 0xd6deeb)],
            [("}", 0xd6deeb)],
            [("", 0xd6deeb)],
            [("// Two seats by the window, please.", 0x637777)],
            [("book", 0x82aaff), ("({ name: ", 0xd6deeb), ("\"Robin\"", 0xecc48d), (", party: ", 0xd6deeb), ("2", 0xf78c6c), (" })", 0xd6deeb)]
        ]
        for (row, tokens) in code.enumerated() {
            let y = frame.minY + 62 + CGFloat(row) * 25
            text("\(row + 1)", at: NSPoint(x: sidebar.maxX + 34, y: y), size: 13, color: NSColor(hex: 0x4b5468), alignment: .right, monospaced: true)
            var x = sidebar.maxX + 52
            for (token, color) in tokens {
                x += text(token, at: NSPoint(x: x, y: y), size: 13.5, color: NSColor(hex: color), monospaced: true).width
            }
        }
    }

    private static func mail(_ frame: NSRect) {
        fill(NSRect(x: frame.minX, y: frame.minY, width: 200, height: frame.height), NSColor(hex: 0x123f82))
        for (index, folder) in ["Inbox", "Sent", "Drafts", "Archive"].enumerated() {
            text(folder, at: NSPoint(x: frame.minX + 24, y: frame.minY + 60 + CGFloat(index) * 34), size: 15, weight: index == 0 ? .bold : .regular, color: .white)
        }
        for (index, subject) in ["Opening day checklist", "Photos for the menu", "Shift plan for March", "Invoice 0142", "Lunch on Friday?"].enumerated() {
            let row = NSRect(x: frame.minX + 200, y: frame.minY + 44 + CGFloat(index) * 84, width: 320, height: 84)
            fill(row, NSColor(hex: index == 0 ? 0x2a3a5c : 0x22252d))
            text(subject, at: NSPoint(x: row.minX + 20, y: row.minY + 16), size: 15, weight: .semibold, color: ink, maxWidth: 280)
            textLines(in: NSRect(x: row.minX + 20, y: row.minY + 45, width: 270, height: 30), widths: [0.9, 0.5], color: faint)
        }
        let message = NSRect(x: frame.minX + 556, y: frame.minY + 60, width: frame.width - 600, height: frame.height)
        text("Opening day checklist", at: message.origin, size: 24, weight: .bold, color: ink)
        textLines(in: message.offsetBy(dx: 0, dy: 60), widths: [0.96, 0.9, 0.94, 0.4, 0.0, 0.92, 0.86, 0.95, 0.62], height: 9, gap: 16, color: faint)
    }

    private static func document(_ frame: NSRect) {
        fill(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 44), NSColor(hex: 0x2b579a))
        text("Essay draft", at: NSPoint(x: frame.midX, y: frame.minY + 12), size: 15, weight: .medium, color: .white, alignment: .center)
        let page = NSRect(x: frame.minX + frame.width * 0.12, y: frame.minY + 72, width: frame.width * 0.76, height: frame.height)
        fill(page, NSColor(hex: 0x191b20))
        text("Why we forget", at: NSPoint(x: page.minX + 60, y: page.minY + 54), size: 30, weight: .bold, color: ink)
        textLines(
            in: NSRect(x: page.minX + 60, y: page.minY + 120, width: page.width - 120, height: 500),
            widths: [0.98, 0.95, 0.97, 0.92, 0.5, 0, 0.96, 0.98, 0.9, 0.94, 0.7, 0, 0.97, 0.93, 0.95, 0.38], height: 9, gap: 17, color: faint
        )
    }

    private static func slides(_ frame: NSRect) {
        fill(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 44), NSColor(hex: 0x30333c))
        text("Lecture 8.pdf", at: NSPoint(x: frame.midX, y: frame.minY + 13), size: 14, weight: .medium, color: ink, alignment: .center)
        for index in 0..<2 {
            let slide = NSRect(x: frame.minX + 40, y: frame.minY + 72 + CGFloat(index) * (frame.width * 0.5 + 24), width: frame.width - 80, height: frame.width * 0.5)
            fill(slide, .white, radius: 4)
            text(["The forgetting curve", "Spaced repetition"][index], at: NSPoint(x: slide.minX + 30, y: slide.minY + 24), size: 22, weight: .bold, color: NSColor(hex: 0x23262f))
            let curve = NSBezierPath()
            curve.move(to: NSPoint(x: slide.minX + 40, y: slide.minY + 80))
            curve.curve(
                to: NSPoint(x: slide.maxX - 40, y: slide.maxY - 40),
                controlPoint1: NSPoint(x: slide.minX + 90, y: slide.maxY - 40),
                controlPoint2: NSPoint(x: slide.midX, y: slide.maxY - 40)
            )
            NSColor(hex: [0x2c9c84, 0xef6f6c][index]).setStroke()
            curve.lineWidth = 5
            curve.stroke()
        }
    }

    // MARK: - Shared and personal apps

    private static func chat(_ frame: NSRect) {
        fill(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 56), NSColor(hex: 0x1f2c33))
        fill(NSRect(x: frame.minX + 92, y: frame.minY + 11, width: 34, height: 34), NSColor(hex: 0xf4a261), radius: 17)
        text("Climbing crew", at: NSPoint(x: frame.minX + 138, y: frame.minY + 18), size: 15.5, weight: .semibold, color: ink)
        let messages: [(String, Bool)] = [
            ("Boulder hall at seven?", false), ("In! Finishing the menu page first", true),
            ("Bring the good chalk", false), ("Always", true), ("Table is booked for after", false)
        ]
        var y = frame.minY + 78
        for (message, isOwn) in messages {
            let width = min(frame.width - 80, CGFloat(message.count) * 8.2 + 34)
            let bubble = NSRect(x: isOwn ? frame.maxX - 22 - width : frame.minX + 22, y: y, width: width, height: 38)
            fill(bubble, NSColor(hex: isOwn ? 0x075e4d : 0x22303a), radius: 12)
            text(message, at: NSPoint(x: bubble.minX + 15, y: bubble.minY + 9), size: 15, color: ink, maxWidth: width - 24)
            y += 52
        }
    }

    private static func files(_ frame: NSRect) {
        fill(NSRect(x: frame.minX, y: frame.minY, width: 156, height: frame.height), NSColor(hex: 0x2b2e38))
        text("Documents", at: NSPoint(x: frame.minX + 178, y: frame.minY + 12), size: 15, weight: .bold, color: ink)
        for (index, place) in ["Recents", "Documents", "Downloads", "Pictures"].enumerated() {
            text(place, at: NSPoint(x: frame.minX + 24, y: frame.minY + 52 + CGFloat(index) * 28), size: 13.5, weight: index == 1 ? .semibold : .regular, color: ink)
        }
        let folder = NSImage(named: NSImage.folderName) ?? NSImage()
        for (index, name) in ["Contracts", "Lectures", "Photos", "Recipes", "Taxes", "Travel"].enumerated() {
            let x = frame.minX + 190 + CGFloat(index % 3) * 124
            let y = frame.minY + 60 + CGFloat(index / 3) * 124
            draw(folder, in: NSRect(x: x, y: y, width: 74, height: 74))
            text(name, at: NSPoint(x: x + 37, y: y + 80), size: 13, color: ink, alignment: .center)
        }
    }

    private static func workNotes(_ frame: NSRect) {
        notes(frame, title: "Launch day", items: ["Print the new menu", "Update opening hours", "Coffee for the team", "Reply to the baker"])
    }

    private static func studyNotes(_ frame: NSRect) {
        notes(frame, title: "Exam plan", items: ["Chapters 1 to 4", "Flash cards", "Old exams", "Sleep"])
    }

    private static func notes(_ frame: NSRect, title: String, items: [String]) {
        fill(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 44), NSColor(hex: 0x2c2b27))
        text(title, at: NSPoint(x: frame.minX + 34, y: frame.minY + 66), size: 27, weight: .bold, color: ink)
        for (index, item) in items.enumerated() {
            let y = frame.minY + 122 + CGFloat(index) * 40
            symbol(index < 2 ? "checkmark.circle.fill" : "circle", center: NSPoint(x: frame.minX + 45, y: y + 11), size: 18, color: NSColor(hex: 0xffc933), badge: index < 2 ? .black : nil)
            text(item, at: NSPoint(x: frame.minX + 68, y: y), size: 18, color: ink)
        }
    }

    private static func photos(_ frame: NSRect) {
        let tile = (frame.width - 80) / 4
        let colors: [UInt32] = [0xf9a35a, 0x4f9dde, 0x7cc6a4, 0xd1495b, 0xf5d491, 0x5d5fef, 0x3d7ea6, 0xee6c55, 0xa9d98b, 0xc07cf0, 0x1f8f78, 0xf2c14e]
        for (index, color) in colors.enumerated() {
            let base = NSColor(hex: color)
            fill(
                NSRect(x: frame.minX + 25 + CGFloat(index % 4) * (tile + 10), y: frame.minY + 60 + CGFloat(index / 4) * (tile * 0.72 + 10), width: tile, height: tile * 0.72),
                from: base,
                to: base.blended(withFraction: 0.45, of: .black) ?? base,
                radius: 8
            )
        }
    }

    private static func music(_ frame: NSRect) {
        let cover = NSRect(x: frame.minX + 40, y: frame.minY + 64, width: frame.height * 0.5, height: frame.height * 0.5)
        fill(cover, from: NSColor(hex: 0xfa5c7c), to: NSColor(hex: 0x6a3df0), radius: 12)
        text("Evening Mix", at: NSPoint(x: cover.maxX + 32, y: cover.minY + 12), size: 28, weight: .bold, color: .white)
        text("24 songs", at: NSPoint(x: cover.maxX + 32, y: cover.minY + 54), size: 17, color: NSColor.white.withAlphaComponent(0.6))
        let bar = NSRect(x: frame.minX + 40, y: frame.maxY - 90, width: frame.width - 80, height: 6)
        fill(bar, NSColor.white.withAlphaComponent(0.18), radius: 3)
        fill(NSRect(x: bar.minX, y: bar.minY, width: bar.width * 0.38, height: 6), NSColor(hex: 0xfa5c7c), radius: 3)
        for (index, name) in ["backward.fill", "pause.fill", "forward.fill"].enumerated() {
            symbol(name, center: NSPoint(x: frame.midX + CGFloat(index - 1) * 56, y: frame.maxY - 48), size: index == 1 ? 26 : 20, color: .white)
        }
    }
}
