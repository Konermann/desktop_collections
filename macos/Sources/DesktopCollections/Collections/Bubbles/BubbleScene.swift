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

/// Where everything is on the page, also on the way from one arrangement to the next.
struct BubbleScene {
    /// Something that reacts to the pointer and to the keyboard.
    enum Element: Hashable {
        case app(String)
        case addButton(BubbleID)
        case title(BubbleID)
        /// The dots next to the name of a collection.
        case menu(BubbleID)
        case bubble(BubbleID)
    }

    /// Shared apps get a bit more room than they need, so that the overlap is easy to see.
    private static let sharedMargin = 6.0
    /// The name of an app takes this much of its cell. Without it, the icon is in the middle.
    private static let nameShift = 9.5
    static let addButtonSize = 26.0

    private(set) var content = BubbleContent()
    private(set) var layout = BubbleLayout([], in: .zero)
    private(set) var area = CGRect.zero
    private(set) var motion = BubbleMotion()
    /// Bubbles in the order in which they appeared, also those that are on their way out.
    private(set) var bubbles: [BubbleID] = []
    private var titles: [BubbleID: BubbleTitle] = [:]
    private var seeds: [BubbleID: Double] = [:]
    private var groups: [(number: Int, apps: Set<String>)] = []
    private var lastGroup = 0

    // MARK: Changes

    /// - Parameters:
    ///   - obstacles: Parts of the area that are not free.
    ///   - time: When the change starts. Without a time, everything is there at once.
    ///   - origin: Where a part comes from, and where it goes when it disappears.
    mutating func show(
        _ content: BubbleContent,
        titles: [BubbleID: BubbleTitle],
        in area: CGRect,
        beside obstacles: [CGRect] = [],
        at time: Double?,
        origin: (BubblePart) -> CGPoint? = { _ in nil }
    ) {
        let stretch = self.area.isEmpty
            ? CGSize(width: 1, height: 1)
            : CGSize(width: area.width / self.area.width, height: area.height / self.area.height)
        layout = BubbleLayout(
            Self.bubbles(of: content, titles),
            in: area.size,
            beside: obstacles.map { $0.offsetBy(dx: -area.minX, dy: -area.minY) },
            near: places(for: content, stretch: stretch)
        )
        self.content = content
        self.area = area
        self.titles = titles

        let new = poses()
        var motion = motion
        motion.move(to: new, at: time, stretch: stretch) { part, pose, starts in
            entrance(of: part, to: pose, starts, origin)
        } exit: { part, pose in
            exit(of: part, from: pose, new, origin)
        }
        self.motion = motion
        bubbles = bubbles.filter { motion.ends[.home($0)] != nil }
        for bubble in content.bubbles where !bubbles.contains(bubble.id) {
            bubbles.append(bubble.id)
            seeds[bubble.id] = seeds[bubble.id] ?? Double(seeds.count)
        }
    }

    private static func bubbles(of content: BubbleContent, _ titles: [BubbleID: BubbleTitle]) -> [BubbleLayout.Bubble] {
        let numbers = Dictionary(uniqueKeysWithValues: content.apps.enumerated().map { ($1.id, $0) })
        return content.bubbles.map { bubble in
            BubbleLayout.Bubble(
                title: titles[bubble.id]?.name ?? .zero,
                note: titles[bubble.id]?.note ?? .zero,
                apps: content.apps(in: bubble.id).compactMap { numbers[$0.id] },
                hasAddButton: bubble.id != .unsorted
            )
        }
    }

    /// Where the bubbles are now, seen from the corner of the area. If their order changes, they swap places.
    private func places(for new: BubbleContent, stretch: CGSize) -> [CGPoint?] {
        let old = content.bubbles.map(\.id).filter { new[$0] != nil }
        var next = old.makeIterator()
        return new.bubbles.map { bubble in
            guard old.contains(bubble.id), let place = next.next(), let home = motion.ends[.home(place)] else {
                return nil
            }
            return CGPoint(x: (home.center.x - area.minX) * stretch.width, y: (home.center.y - area.minY) * stretch.height)
        }
    }

    private mutating func poses() -> [BubblePart: BubblePose] {
        var poses: [BubblePart: BubblePose] = [:]
        let names = layout.scale.showsNames ? 1.0 : 0
        func inArea(_ point: CGPoint) -> CGPoint {
            point.moved(x: area.minX, y: area.minY)
        }
        for (index, bubble) in content.bubbles.enumerated() {
            let home = layout.homes[index]
            poses[.home(bubble.id)] = BubblePose(center: inArea(home.center), size: home.radius)
            poses[.title(bubble.id)] =
                BubblePose(center: inArea(layout.titles[index]), size: 0, names: layout.scale.showsNotes ? 1 : 0)
            if let button = layout.addButtons[index] {
                poses[.addButton(bubble.id)] = BubblePose(center: inArea(button), size: Self.addButtonSize, names: names)
            }
        }
        for (index, center) in layout.apps {
            poses[.app(content.apps[index].id)] = BubblePose(center: inArea(center), size: layout.scale.icon, names: names)
        }
        for (group, number) in zip(layout.groups, nextGroupNumbers()) {
            for index in group.bubbles {
                poses[.branch(content.bubbles[index].id, group: number)] =
                    BubblePose(center: inArea(group.disc.center), size: group.disc.radius + Self.sharedMargin)
            }
        }
        return poses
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

    /// Bubbles grow, and apps come out of the button that has added them.
    private func entrance(
        of part: BubblePart, to end: BubblePose, _ starts: [BubblePart: BubblePose], _ origin: (BubblePart) -> CGPoint?
    ) -> BubblePose {
        var pose = end
        switch part {
        case .home, .title, .addButton:
            pose.center = origin(part) ?? end.center
            pose.size = 0
            pose.opacity = 0
        case .branch(let id, _):
            let home = starts[.home(id)] ?? end
            pose = BubblePose(center: home.center, size: home.size * 0.6)
        case .app(let id):
            let bubble = content.app(id)?.bubbles.first
            let source = bubble.flatMap { starts[.addButton($0)] ?? starts[.home($0)] }
            pose.center = origin(part) ?? source?.center ?? end.center
            pose.size = 0
            pose.opacity = 0
        }
        return pose
    }

    private func exit(
        of part: BubblePart, from start: BubblePose, _ new: [BubblePart: BubblePose], _ origin: (BubblePart) -> CGPoint?
    ) -> BubblePose {
        var pose = start
        pose.opacity = 0
        pose.center = origin(part) ?? start.center
        switch part {
        case .home, .title, .addButton:
            pose.size = 0
        case .branch(let id, _):
            let home = new[.home(id)]
            pose = BubblePose(center: home?.center ?? pose.center, size: (home?.size ?? 0) * 0.6, opacity: 0)
        case .app:
            pose.size *= 0.3
        }
        return pose
    }

    // MARK: Dragging

    /// An app leaves its place alone. A bubble takes its own apps along, and stretches to those that it shares.
    mutating func drag(_ element: Element, by way: CGSize) {
        switch element {
        case .app(let id):
            motion.drag([.app(id)], by: way)
        case .addButton(let id), .title(let id), .menu(let id), .bubble(let id):
            let own = content.apps.filter { $0.bubbles == [id] }.map { BubblePart.app($0.id) }
            motion.drag(Set([.home(id), .title(id), .addButton(id)] + own), by: way)
        }
    }

    mutating func endDrag(at time: Double?) {
        motion.endDrag(at: time)
    }

    // MARK: Moments

    /// The icon of an app or an add button, without its name.
    func iconFrame(of part: BubblePart, at time: Double) -> CGRect? {
        motion.pose(of: part, at: time).map { Self.iconFrame($0) }
    }

    static func iconFrame(_ pose: BubblePose) -> CGRect {
        CGRect(origin: pose.center, size: .zero)
            .insetBy(dx: -pose.size / 2, dy: -pose.size / 2)
            .offsetBy(dx: 0, dy: -nameShift * pose.names)
    }

    /// The area that belongs to an element.
    func frame(of element: Element, at time: Double) -> CGRect? {
        switch element {
        case .app(let id):
            return motion.pose(of: .app(id), at: time).map { pose in
                CGRect(origin: pose.center, size: .zero).insetBy(dx: -layout.scale.cell.width / 2, dy: -layout.scale.cell.height / 2)
            }
        case .addButton(let id):
            return iconFrame(of: .addButton(id), at: time)?.insetBy(dx: -6, dy: -6)
        case .title(let id):
            guard let pose = motion.pose(of: .title(id), at: time), let title = titles[id] else {
                return nil
            }
            let size = title.size(notes: pose.names)
            return CGRect(origin: pose.center, size: .zero).insetBy(dx: -size.width / 2 - 4, dy: -size.height / 2)
        case .menu(let id):
            return id.collectionID == nil ? nil : frame(of: .title(id), at: time).map { title in
                CGRect(x: title.maxX, y: title.minY, width: 22, height: 18)
            }
        case .bubble(let id):
            return motion.pose(of: .home(id), at: time).map { pose in
                CGRect(origin: pose.center, size: .zero).insetBy(dx: -pose.size, dy: -pose.size)
            }
        }
    }

    /// What is under a point.
    func element(at point: CGPoint, time: Double) -> Element? {
        let bubbles = content.bubbles.map(\.id)
        let elements = content.apps.map { Element.app($0.id) } +
            bubbles.map { .addButton($0) } + bubbles.map { .title($0) } + bubbles.map { .menu($0) }
        if let hit = elements.first(where: { frame(of: $0, at: time)?.contains(point) == true }) {
            return hit
        }
        return deepestBubble(at: point, time: time).map(Element.bubble)
    }

    /// All bubbles that a point is in. More than one where they overlap.
    func bubbles(at point: CGPoint, time: Double) -> Set<BubbleID> {
        Set(content.bubbles.map(\.id).filter { (cloud(of: $0, at: time, wobble: 0)?.depth(at: point) ?? -1) > 0 })
    }

    private func deepestBubble(at point: CGPoint, time: Double) -> BubbleID? {
        let depths = content.bubbles.map { ($0.id, cloud(of: $0.id, at: time, wobble: 0)?.depth(at: point) ?? -1) }
        return depths.filter { $0.1 > 0 }.max { $0.1 < $1.1 }?.0
    }

    /// The shape of a bubble, without its colors.
    /// - Parameters:
    ///   - wobble: The time for the motion of its outline.
    ///   - swelling: How much larger it is than usual.
    func cloud(of id: BubbleID, at time: Double, wobble: Double, swelling: Double = 0) -> BubbleCloud? {
        guard let home = motion.pose(of: .home(id), at: time), home.size > 0, let seed = seeds[id] else {
            return nil
        }
        var cloud = BubbleCloud()
        let disc = BubbleLayout.Disc(center: home.center, radius: home.size + swelling)
        cloud.add(disc, waves: CloudWaves(seed: seed, time: wobble))
        for part in motion.ends.keys {
            guard case .branch(id, let group) = part, let branch = motion.pose(of: part, at: time), branch.size > 0 else {
                continue
            }
            let shared = BubbleLayout.Disc(center: branch.center, radius: branch.size + swelling / 2)
            cloud.add(shared, waves: CloudWaves(seed: seed * 7 + Double(group), time: wobble))
            cloud.connect(disc, shared)
        }
        return cloud
    }
}
