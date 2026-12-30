import Foundation

/// A short scene that shows what an answer means. Squares are apps, and each collection has its color.
enum PictureScene: Hashable {
    case quickAccess(SwitcherEverywhereAppsDisplayMode)
    case option(SwitcherOption, isOn: Bool)
    case windows(perCollection: Bool)

    static let size = CGSize(width: 150, height: 72)

    /// Then it starts again.
    var length: Double {
        switch self {
        case .option(.staysOnDesktop, _), .windows: 4.2
        default: 3.4
        }
    }

    /// The first moment is also the result.
    func shapes(at seconds: Double) -> [PictureShape] {
        let time = PictureTime(seconds: seconds)
        return switch self {
        case .quickAccess(.separateTopRow): ownRow(time)
        case .quickAccess(.mergedIntoCollections): inEveryCollection(time)
        case .quickAccess(.hidden): onlyFoundBySearch(time)
        case .option(.connectsSameApp, let isOn): sameApp(time, isConnected: isOn)
        case .option(.fitsIcons, let isOn): freeSpace(time, isUsed: isOn)
        case .option(.enlargesOftenUsedApps, let isOn): oftenUsedApp(time, grows: isOn)
        case .option(.searchesAllCollections, let isOn): search(time, findsAll: isOn)
        case .option(.staysOnDesktop, let isOn): upAndDown(time, desktopStays: isOn)
        case .option(.opensMissingWindow, let isOn): missingWindow(time, opens: isOn)
        case .windows(let perCollection): windows(time, perCollection: perCollection)
        }
    }

    // MARK: Quick Access

    private func ownRow(_ time: PictureTime) -> [PictureShape] {
        let down = time.step(0.4) - time.step(2.1)
        return apps(row(3, y: 14), .special) +
            apps(row(5, y: 36), .firstCollection, current(1 - down)) +
            apps(row(3, y: 58), .secondCollection, current(down))
    }

    private func inEveryCollection(_ time: PictureTime) -> [PictureShape] {
        let down = time.step(0.4) - time.step(2.1)
        let first = row(7, y: 25), second = row(5, y: 47)
        return apps(first.prefix(4), .firstCollection, current(1 - down)) +
            apps(first.suffix(3), .special, current(1 - down)) +
            apps(second.prefix(2), .secondCollection, current(down)) +
            apps(second.suffix(3), .special, current(down))
    }

    private func onlyFoundBySearch(_ time: PictureTime) -> [PictureShape] {
        let typed = time.step(0.4) - time.step(2.7), found = time.step(0.9) - time.step(2.7)
        return apps(row(5, y: 25), .firstCollection, 1 - found) +
            apps(row(3, y: 47), .secondCollection, current(0) * (1 - found)) +
            searchField("no", typed: typed, opacity: typed) +
            apps([square(x: 75, y: 44, size: 20)], .special, found)
    }

    private func sameApp(_ time: PictureTime, isConnected: Bool) -> [PictureShape] {
        let top = row(3, y: 13), bottom = row(5, y: 57)
        let isPointedAt = 1 + 0.25 * (time.press(at: 0.5) + time.press(at: 1.5))
        var shapes = apps(top.dropFirst(), .special, 0.35) +
            apps(bottom.indices.filter { $0 != 3 }.map { bottom[$0] }, .firstCollection, 0.5) +
            apps([top[0].resized(by: isPointedAt), bottom[3].resized(by: isPointedAt)], .special)
        if isConnected {
            let start = CGPoint(x: top[0].midX, y: top[0].maxY + 2), end = CGPoint(x: bottom[3].midX, y: bottom[3].minY - 2)
            shapes.append(PictureShape(kind: .line(start, end, progress: time.again(at: 0.7, 0.7)), color: .special))
        }
        return shapes
    }

    // MARK: Behavior

    private func search(_ time: PictureTime, findsAll: Bool) -> [PictureShape] {
        let typed = time.again(at: 0.7), found = time.again(at: 1.1, 0.6)
        let first = row(5, y: 34), second = row(4, y: 56)
        let results = findsAll ? row(2, y: 46, size: 20, gap: 8) : row(1, y: 46, size: 20)
        func others(_ row: [CGRect], than match: Int) -> [CGRect] {
            row.indices.filter { $0 != match }.map { row[$0] }
        }
        return searchField("ma", typed: typed, opacity: 1) +
            apps(others(first, than: 1), .firstCollection, 1 - found) +
            apps(others(second, than: 2), .secondCollection, current(0) * (1 - found)) +
            apps([first[1].moved(toward: results[0], by: found)], .firstCollection) +
            (findsAll
                ? apps([second[2].moved(toward: results[1], by: found)], .secondCollection, current(found))
                : apps([second[2]], .secondCollection, current(0) * (1 - found)))
    }

    /// A display with two windows, and the switcher in front of it.
    private func upAndDown(_ time: PictureTime, desktopStays: Bool) -> [PictureShape] {
        let down = desktopStays ? time.again(at: 0.9) : time.again(at: 0.9) - time.step(2.0) + time.step(3.1)
        // An app is chosen, so that the desktop may change now. In the end, everything is as before.
        let chosen = desktopStays ? time.step(2.2) - time.step(3.7) : 0
        let desktop = desktopStays ? chosen : down
        let display = CGRect(x: 27, y: 3, width: 96, height: 60)
        func windows(_ color: PictureShape.Color, _ opacity: Double) -> [PictureShape] {
            [CGRect(x: 32, y: 8, width: 46, height: 34), CGRect(x: 70, y: 22, width: 48, height: 36)].map {
                PictureShape(kind: .box($0, radius: 3), color: color, opacity: 0.5 * opacity)
            }
        }
        let bottomRow = row(3, y: 41, size: 8, gap: 4)
        let press = 1 + 0.3 * (desktopStays ? time.press(at: 1.8) : 0)
        let switcher = [PictureShape(kind: .box(CGRect(x: 44, y: 18, width: 62, height: 32), radius: 6), color: .panel)] +
            apps(row(4, y: 28, size: 8, gap: 4), .firstCollection, current(1 - down)) +
            apps([bottomRow[0].resized(by: press)] + bottomRow.dropFirst(), .secondCollection, current(down))
        return [
            PictureShape(kind: .box(display, radius: 5), color: .firstCollection, opacity: 0.22 * (1 - desktop)),
            PictureShape(kind: .box(display, radius: 5), color: .secondCollection, opacity: 0.22 * desktop)
        ] + windows(.firstCollection, 1 - desktop) + windows(.secondCollection, desktop) + [
            PictureShape(kind: .outline(display, radius: 5, isDashed: false), color: .ink, opacity: 0.45),
            PictureShape(kind: .box(CGRect(x: 62, y: 66, width: 26, height: 3), radius: 1.5), color: .ink, opacity: 0.3)
        ] + switcher.map { $0.faded(by: 1 - chosen) }
    }

    private func missingWindow(_ time: PictureTime, opens: Bool) -> [PictureShape] {
        let place = CGRect(x: 48, y: 3, width: 54, height: 38)
        let switcher = row(5, y: 59)
        let press = 1 + 0.3 * (time.press(at: 0.6) + (opens ? 0 : time.press(at: 1.6)))
        let shapes = apps(switcher.prefix(2) + switcher.suffix(2), .firstCollection, 0.5) +
            apps([switcher[2].resized(by: press)], .special)
        guard opens else {
            return shapes + [PictureShape(kind: .outline(place, radius: 4, isDashed: true), color: .ink, opacity: 0.35)]
        }
        let open = time.again(at: 0.8, 0.5)
        return shapes + window(switcher[2].moved(toward: place, by: open), .special, open)
    }

    // MARK: Icons

    /// Three apps have the whole width, then more of them come.
    private func freeSpace(_ time: PictureTime, isUsed: Bool) -> [PictureShape] {
        let more = time.step(0.5, 0.6) - time.step(2.3, 0.6)
        let few = isUsed ? row(3, y: 36, size: 34, gap: 8) : row(3, y: 36)
        let many = row(8, y: 36)
        let panel = PictureShape(kind: .box(CGRect(x: 8, y: 12, width: 134, height: 48), radius: 9), color: .ink, opacity: 0.08)
        let old = few.indices.map { few[$0].moved(toward: many[$0 + 2], by: more) }
        let new = [0, 1, 5, 6, 7].map { many[$0].resized(by: more) }
        return [panel] + apps(old, .firstCollection) + apps(new, .firstCollection, more)
    }

    private func oftenUsedApp(_ time: PictureTime, grows: Bool) -> [PictureShape] {
        let presses = [0.7, 1.2, 1.7]
        let press = presses.map { time.press(at: $0) }.reduce(0, +)
        let use = 1 - time.step(0.1, 0.35) + presses.map { time.step($0, 0.4) }.reduce(0, +) / 3
        let equal = row(5, y: 36, size: 15, gap: 7)
        let large = CGRect(x: 42, y: 21, width: 30, height: 30)
        let small = [16, 80, 100, 120].map { square(x: $0 + 6.5, y: 36, size: 13) }
        let others = [0, 2, 3, 4].map { equal[$0] }
        let growth = grows ? use : 0
        return apps(zip(others, small).map { $0.moved(toward: $1, by: growth) }, .firstCollection, 0.5) +
            apps([equal[1].moved(toward: large, by: growth).resized(by: 1 + 0.15 * press)], .special)
    }

    // MARK: Windows

    /// Two desktops, and the app that somebody chooses on both.
    private func windows(_ time: PictureTime, perCollection: Bool) -> [PictureShape] {
        let first = CGRect(x: 6, y: 3, width: 64, height: 44), second = first.offsetBy(dx: 74, dy: 0)
        let right = time.step(0.4) - time.step(perCollection ? 3.2 : 1.9)
        let press = time.press(at: 1.3)
        func desktop(_ frame: CGRect, _ color: PictureShape.Color, isCurrent: Double) -> [PictureShape] {
            [
                PictureShape(kind: .box(frame, radius: 5), color: color, opacity: 0.12 + 0.2 * isCurrent),
                PictureShape(kind: .outline(frame, radius: 5, isDashed: false), color: color, opacity: 0.35 + 0.65 * isCurrent)
            ]
        }
        func ownWindow(in desktop: CGRect) -> [PictureShape] {
            window(desktop.insetBy(dx: 12, dy: 8), .special, 1)
        }
        return desktop(first, .firstCollection, isCurrent: 1 - right) +
            desktop(second, .secondCollection, isCurrent: right) +
            ownWindow(in: first) +
            (perCollection ? ownWindow(in: second) : []) +
            apps([square(x: 75, y: 61, size: 14).resized(by: 1 + 0.3 * press)], .special)
    }
}

// MARK: - Parts

private extension PictureShape {
    func faded(by share: Double) -> Self {
        PictureShape(kind: kind, color: color, opacity: opacity * share)
    }
}

/// The collection that somebody looks at stands out.
private func current(_ share: Double) -> Double {
    0.35 + 0.65 * share
}

private func square(x: Double, y: Double, size: Double) -> CGRect {
    CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)
}

/// Places for apps next to each other, in the middle of the picture.
private func row(_ count: Int, y: Double, size: Double = 12, gap: Double = 4) -> [CGRect] {
    let middle = Double(count - 1) / 2
    return (0..<count).map { square(x: PictureScene.size.width / 2 + (Double($0) - middle) * (size + gap), y: y, size: size) }
}

private func apps(_ frames: some Sequence<CGRect>, _ color: PictureShape.Color, _ opacity: Double = 1) -> [PictureShape] {
    frames.map { PictureShape(kind: .box($0, radius: $0.width / 4), color: color, opacity: opacity) }
}

private func searchField(_ text: String, typed: Double, opacity: Double) -> [PictureShape] {
    let frame = CGRect(x: 51, y: 1, width: 48, height: 15)
    let letters = String(text.prefix(Int((Double(text.count) * typed).rounded())))
    return [
        PictureShape(kind: .box(frame, radius: 7.5), color: .ink, opacity: 0.1 * opacity),
        PictureShape(kind: .text(letters, CGPoint(x: frame.midX, y: frame.midY)), color: .ink, opacity: opacity)
    ]
}

private func window(_ frame: CGRect, _ color: PictureShape.Color, _ opacity: Double) -> [PictureShape] {
    let buttons = (0..<3).map { CGRect(x: frame.minX + 4 + Double($0) * 4.5, y: frame.minY + 4, width: 2.5, height: 2.5) }
    return [
        PictureShape(kind: .box(frame, radius: 4), color: .panel, opacity: opacity),
        PictureShape(kind: .box(frame, radius: 4), color: color, opacity: 0.25 * opacity),
        PictureShape(kind: .outline(frame, radius: 4, isDashed: false), color: color, opacity: 0.9 * opacity)
    ] + buttons.map { PictureShape(kind: .box($0, radius: 1.25), color: color, opacity: opacity * opacity) }
}
