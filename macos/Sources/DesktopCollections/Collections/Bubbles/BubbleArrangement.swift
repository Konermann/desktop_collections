import Foundation

/// How much space the name of a bubble takes, and the note below it.
struct BubbleTitle {
    var name: CGSize
    var note = CGSize.zero

    /// - Parameter notes: How visible the note is.
    func size(notes: Double) -> CGSize {
        CGSize(
            width: name.width + max(note.width - name.width, 0) * notes,
            height: name.height + note.height * notes
        )
    }
}

/// How somebody has arranged the bubbles, as parts of the area. It looks the same if the area has another size.
struct ChosenPlaces: Equatable {
    var middles: [BubbleID: CGPoint] = [:]
    /// How large an app is with the space around it.
    var appSize = 0.0

    var isEmpty: Bool {
        middles.isEmpty
    }
}

/// Where every part of the bubbles rests, and which parts move together.
struct BubbleArrangement {
    /// Something that moves on its own.
    struct Disc {
        let id: BubbleDisc
        /// The part whose place is also the place of the disc.
        let part: BubblePart
        /// The homes that a shared disc touches, as positions in the list of all discs.
        var homes: [Int] = []
    }

    /// Shared apps get a bit more room than they need, so that the overlap is easy to see.
    private static let sharedMargin = 6.0
    private static let addButtonSize = 26.0

    private(set) var content = BubbleContent()
    private(set) var layout = BubbleLayout([], in: .zero)
    private(set) var area = CGRect.zero
    private(set) var poses: [BubblePart: BubblePose] = [:]
    /// First all homes, then all shared discs.
    private(set) var discs: [Disc] = []
    private var discOfApp: [String: BubbleDisc] = [:]
    private var groups: [(number: Int, apps: Set<String>)] = []
    private var lastGroup = 0
    /// How the app has arranged the bubbles itself, in their order. They go back there after somebody has moved them.
    private var automatic = (ids: [BubbleID](), places: ChosenPlaces(), layout: BubbleLayout([], in: .zero))

    /// - Parameters:
    ///   - obstacles: Parts of the area that are not free.
    mutating func show(
        _ new: BubbleContent,
        titles: [BubbleID: BubbleTitle],
        in area: CGRect,
        beside obstacles: [CGRect],
        places: ChosenPlaces
    ) {
        let numbers = Dictionary(uniqueKeysWithValues: new.apps.enumerated().map { ($1.id, $0) })
        let bubbles = new.bubbles.map { bubble in
            BubbleLayout.Bubble(
                title: titles[bubble.id]?.name ?? .zero,
                note: titles[bubble.id]?.note ?? .zero,
                apps: new.apps(in: bubble.id).compactMap { numbers[$0.id] },
                hasAddButton: bubble.id != .unsorted
            )
        }
        let obstacles = obstacles.map { $0.offsetBy(dx: -area.minX, dy: -area.minY) }
        var layout = automatic.layout
        if !places.isEmpty || !layout.isMade(for: bubbles, in: area.size, beside: obstacles) {
            layout = BubbleLayout(
                bubbles,
                in: area.size,
                beside: obstacles,
                near: starts(of: new, places, in: area),
                appSize: places.isEmpty ? nil : places.appSize * Self.side(of: area)
            )
        }
        content = new
        self.area = area
        take(layout)
        if places.isEmpty {
            automatic = (new.bubbles.map(\.id), self.places, layout)
        }
    }

    /// The side of a square that is as large as an area.
    private static func side(of area: CGRect) -> Double {
        (area.width * area.height).squareRoot()
    }

    /// Where the bubbles start before they make room for each other, seen from the corner of the area.
    private func starts(of new: BubbleContent, _ places: ChosenPlaces, in area: CGRect) -> [CGPoint?] {
        func inArea(_ place: CGPoint) -> CGPoint {
            CGPoint(x: place.x * area.width, y: place.y * area.height)
        }
        if !places.isEmpty {
            let homes = self.places.middles
            return new.bubbles.map { (places.middles[$0.id] ?? homes[$0.id]).map(inArea) }
        }
        // As long as nobody has arranged them, they are in the order of the collections, and swap places with it.
        let homes = automatic.places.middles
        var next = automatic.ids.filter { new[$0] != nil }.makeIterator()
        return new.bubbles.map { homes[$0.id] == nil ? nil : next.next().flatMap { homes[$0] }.map(inArea) }
    }

    /// Where all bubbles are now.
    var places: ChosenPlaces {
        let middles = zip(content.bubbles, layout.homes).map { bubble, home in
            (bubble.id, CGPoint(x: home.center.x / area.width, y: home.center.y / area.height))
        }
        return ChosenPlaces(
            middles: Dictionary(uniqueKeysWithValues: middles), appSize: layout.scale.appSize / max(Self.side(of: area), 1)
        )
    }

    /// The same apps, but in other places.
    mutating func take(_ layout: BubbleLayout) {
        self.layout = layout
        poses = [:]
        discs = []
        let names = layout.scale.showsNames ? 1.0 : 0
        func inArea(_ point: CGPoint) -> CGPoint {
            point.moved(x: area.minX, y: area.minY)
        }
        for (index, bubble) in content.bubbles.enumerated() {
            let home = layout.homes[index]
            discs.append(Disc(id: .home(bubble.id), part: .home(bubble.id)))
            poses[.home(bubble.id)] = BubblePose(center: inArea(home.center), size: home.radius)
            poses[.title(bubble.id)] =
                BubblePose(center: inArea(layout.titles[index]), size: 0, names: layout.scale.showsNotes ? 1 : 0)
            if let button = layout.addButtons[index] {
                poses[.addButton(bubble.id)] = BubblePose(center: inArea(button), size: Self.addButtonSize, names: names)
            }
        }
        discOfApp = [:]
        for (index, center) in layout.apps {
            let app = content.apps[index]
            poses[.app(app.id)] = BubblePose(center: inArea(center), size: layout.scale.icon, names: names)
            discOfApp[app.id] = app.bubbles.first.map(BubbleDisc.home)
        }
        for (group, number) in zip(layout.groups, nextGroupNumbers()) {
            let parts = group.bubbles.map { BubblePart.branch(content.bubbles[$0].id, group: number) }
            discs.append(Disc(id: .shared(number), part: parts[0], homes: group.bubbles))
            for part in parts {
                poses[part] = BubblePose(center: inArea(group.disc.center), size: group.disc.radius + Self.sharedMargin)
            }
            for index in group.apps {
                discOfApp[content.apps[index].id] = .shared(number)
            }
        }
    }

    /// A group is still the same one if it has kept an app, so that its part of a cloud does not jump.
    private mutating func nextGroupNumbers() -> [Int] {
        var free = groups
        groups = layout.groups.map { group in
            let apps = Set(group.apps.map { content.apps[$0].id })
            if let index = free.firstIndex(where: { !$0.apps.isDisjoint(with: apps) }) {
                return (free.remove(at: index).number, apps)
            }
            lastGroup += 1
            return (lastGroup, apps)
        }
        return groups.map(\.number)
    }

    /// The disc that a part moves along with.
    func disc(of part: BubblePart) -> BubbleDisc? {
        switch part {
        case .home(let id), .title(let id), .addButton(let id): .home(id)
        case .branch(_, let group): .shared(group)
        case .app(let id): discOfApp[id]
        }
    }
}
