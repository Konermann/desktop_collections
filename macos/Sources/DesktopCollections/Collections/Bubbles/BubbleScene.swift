import Foundation

/// Where everything is on the page right now. It moves smoothly if the apps change, and swings if somebody touches it.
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

    /// Something that follows the pointer.
    private struct Carried {
        enum Load: Equatable {
            case app(String)
            case bubble(BubbleID)
        }

        let load: Load
        /// Where its middle was when the pointer took it, and where it is now.
        let start: CGPoint
        var middle: CGPoint
        /// Where all homes were before. They come back as soon as there is room again.
        let homes: [CGPoint]
        /// The last time that the others have made room.
        var lastArrangement: (time: Double, middle: CGPoint)
    }

    /// The name of an app takes this much of its cell. Without it, the icon is in the middle.
    private static let nameShift = 9.5
    /// How long a bubble goes on after somebody has let go of it, in seconds, and how far.
    private static let throwTime = 0.18
    private static let longestThrow = 260.0
    /// How far a key moves a bubble.
    private static let nudge = 30.0

    private var arrangement = BubbleArrangement()
    private var motion = BubbleMotion()
    private var physics = BubblePhysics()
    /// Bubbles in the order in which they appeared, also those that are on their way out.
    private(set) var bubbles: [BubbleID] = []
    private var titles: [BubbleID: BubbleTitle] = [:]
    private var seeds: [BubbleID: Double] = [:]
    private var carried: Carried?
    /// Where the pointer was at the last picture.
    private var lastPointer: CGPoint?

    var content: BubbleContent {
        arrangement.content
    }

    var layout: BubbleLayout {
        arrangement.layout
    }

    var area: CGRect {
        arrangement.area
    }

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
        places: ChosenPlaces = .init(),
        at time: Double?,
        origin: (BubblePart) -> CGPoint? = { _ in nil }
    ) {
        let visible = time.map(visiblePoses), before = self.area
        let arrivals = visible.map { self.arrivals(in: content, from: $0) } ?? []
        arrangement.show(content, titles: titles, in: area, beside: obstacles, places: places)
        self.titles = titles
        carried = nil
        if time == nil {
            physics.calm()
        } else {
            physics.keep(arrangement.discs.map(\.id))
        }

        let starts = visible.map { resting(before.isEmpty ? $0 : $0.mapValues { $0.stretched(from: before, to: area) }) }
        var motion = motion
        motion.duration = Motion[.place].time
        motion.move(to: arrangement.poses, at: time ?? 0, from: starts) { part, pose, starts in
            entrance(of: part, to: pose, starts, origin)
        } exit: { part, pose in
            exit(of: part, from: pose, origin)
        }
        self.motion = motion
        bubbles = bubbles.filter { motion.ends[.home($0)] != nil }
        for bubble in content.bubbles where !bubbles.contains(bubble.id) {
            bubbles.append(bubble.id)
            seeds[bubble.id] = seeds[bubble.id] ?? Double(seeds.count)
        }
        physics.feel = Motion[.follow]
        for (bubble, way) in arrivals {
            physics.bump(.home(bubble), toward: way)
        }
    }

    /// The bubbles that get an app now, and the direction from which it comes.
    private func arrivals(in new: BubbleContent, from visible: [BubblePart: BubblePose]) -> [(BubbleID, SIMD2<Double>)] {
        new.apps.flatMap { app in
            app.bubbles.subtracting(content.app(app.id)?.bubbles ?? []).compactMap { bubble in
                guard new[bubble] != nil, let home = visible[.home(bubble)] else {
                    return nil
                }
                let way = SIMD2(home.center) - SIMD2(visible[.app(app.id)]?.center ?? home.center)
                return (bubble, way / max(way.length, 1))
            }
        }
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
        of part: BubblePart, from start: BubblePose, _ origin: (BubblePart) -> CGPoint?
    ) -> BubblePose {
        var pose = start.gone
        pose.center = origin(part) ?? start.center
        switch part {
        case .home, .title, .addButton:
            pose.size = 0
        case .branch(let id, _):
            let home = arrangement.poses[.home(id)]
            pose = BubblePose(center: home?.center ?? pose.center, size: (home?.size ?? 0) * 0.6, opacity: 0)
        case .app:
            pose.size *= 0.3
        }
        return pose
    }

    // MARK: Carrying

    /// Takes an app or a bubble along with the pointer.
    /// - Parameters:
    ///   - way: How far the pointer has come since it took it.
    ///   - time: Without a time, only the bubble itself moves.
    mutating func carry(_ element: Element, by way: CGSize, at time: Double?) {
        let load: Carried.Load, part: BubblePart
        switch element {
        case .app(let id): (load, part) = (.app(id), .app(id))
        case .addButton(let id), .title(let id), .menu(let id), .bubble(let id): (load, part) = (.bubble(id), .home(id))
        }
        guard let start = carried?.load == load ? carried?.start : pose(of: part, at: time)?.center else {
            return
        }
        if carried?.load != load {
            let homes = layout.homes.map(\.center)
            carried = Carried(load: load, start: start, middle: start, homes: homes, lastArrangement: (-.infinity, start))
        }
        let middle = start.moved(x: way.width, y: way.height)
        carried?.middle = middle
        if time == nil, case .bubble(let id) = load, let rest = motion.ends[part] {
            physics.calm(holding: (.home(id), SIMD2(middle) - SIMD2(rest.center)))
        }
    }

    /// The bubble that somebody carries, and its position in the list.
    private var carriedBubble: (id: BubbleID, index: Int)? {
        guard case .bubble(let id) = carried?.load, let index = content.bubbles.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        return (id, index)
    }

    /// The others make room while somebody carries a bubble around.
    private mutating func makeRoom(at time: Double) {
        guard let carried, let bubble = carriedBubble, !motion.isMoving(at: time),
              time - carried.lastArrangement.time > 0.05, carried.middle.distance(to: carried.lastArrangement.middle) > 4 else {
            return
        }
        self.carried?.lastArrangement = (time, carried.middle)
        let middle = carried.middle.moved(x: -area.minX, y: -area.minY)
        rearrange(layout.moving(bubble.index, to: middle, from: carried.homes), at: time)
    }

    /// Somebody lets go of a bubble. It goes on a bit in its direction, and stays there.
    /// - Returns: Where all bubbles are from now on.
    mutating func drop(at time: Double?) -> ChosenPlaces {
        guard let carried, let bubble = carriedBubble else {
            return ChosenPlaces()
        }
        let way = (physics[.home(bubble.id)].speed * Self.throwTime).limited(to: Self.longestThrow)
        let place = carried.middle.moved(x: way.x - area.minX, y: way.y - area.minY)
        rearrange(layout.moving(bubble.index, to: place, from: carried.homes).settled(bubble.index), at: time)
        self.carried = nil
        return arrangement.places
    }

    /// Moves a bubble without a pointer. If another one is in the way, it goes past that one. Apps only get smaller to make
    /// room for the way to shared apps.
    /// - Returns: Where all bubbles are from now on. Nothing if this one cannot go any farther.
    mutating func nudge(_ id: BubbleID, toward direction: SIMD2<Double>, at time: Double?) -> ChosenPlaces? {
        guard let index = content.bubbles.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        let now = layout, homes = now.homes.map(\.center), step = direction * Self.nudge
        var place = homes[index].moved(x: step.x, y: step.y)
        while CGRect(origin: .zero, size: area.size).contains(place) {
            let moved = now.moving(index, to: place, from: homes), layout = moved.settled(index)
            let way = SIMD2(layout.homes[index].center) - SIMD2(homes[index])
            if (way * direction).sum() > Self.nudge / 2, !moved.isTight || layout.scale.appSize >= now.scale.appSize {
                rearrange(layout, at: time)
                return arrangement.places
            }
            place = place.moved(x: step.x, y: step.y)
        }
        return nil
    }

    /// Whatever somebody carries goes back to where it was.
    mutating func putBack(at time: Double?) {
        guard let carried else {
            return
        }
        let back = carriedBubble.map { layout.moving($0.index, to: carried.homes[$0.index], from: carried.homes) }
        rearrange(back ?? layout, at: time)
        self.carried = nil
    }

    /// Takes over other places for the same apps. The discs go there by themselves.
    private mutating func rearrange(_ layout: BubbleLayout, at time: Double?) {
        let visible = time.map(visiblePoses)
        arrangement.take(layout)
        if let time {
            for disc in arrangement.discs {
                if let before = motion.pose(of: disc.part, at: time), let after = arrangement.poses[disc.part] {
                    physics.move(disc.id, restsAt: after.center, instead: before.center)
                }
            }
        } else {
            physics.calm()
        }
        let starts = visible.map(resting)
        motion.duration = Motion[.place].time
        // Whatever was on its way out goes on with that.
        motion.move(to: arrangement.poses, at: time ?? 0, from: starts) { _, pose, _ in pose } exit: { $1.gone }
    }

    // MARK: Moments

    func isMoving(at time: Double) -> Bool {
        motion.isMoving(at: time) || physics.isMoving
    }

    /// Everything goes on until the next picture.
    /// - Parameter pointer: Nothing while it is somewhere else.
    mutating func advance(to time: Double, by seconds: Double, pointer: CGPoint?) {
        makeRoom(at: time)
        var touch = pointer.map { BubblePhysics.Pointer(place: $0, way: SIMD2($0) - SIMD2(lastPointer ?? $0)) }
        lastPointer = pointer
        switch carried?.load {
        case .bubble(let id):
            touch = carried.map { .init(place: $0.middle, held: (.home(id), $0.middle)) }
        case .app:
            // It should not push away the bubble that somebody wants to drop it on.
            touch = nil
        case nil:
            break
        }
        let room = BubblePhysics.Room(area: area, gap: layout.scale.gap, margin: layout.scale.margin)
        physics.feel = Motion[.follow]
        physics.step(bodies(at: time), in: room, touch, by: seconds)
    }

    private func bodies(at time: Double) -> [BubblePhysics.Body] {
        arrangement.discs.compactMap { disc in
            motion.pose(of: disc.part, at: time).map { .init(disc: disc.id, rest: $0.center, radius: $0.size, homes: disc.homes) }
        }
    }

    /// How far a part is away from the place where it rests, because its disc swings.
    private func offset(of part: BubblePart) -> SIMD2<Double> {
        guard let motion = arrangement.disc(of: part).map({ physics[$0] }) else {
            return .zero
        }
        switch part {
        case .home, .branch: return motion.way
        case .title, .addButton, .app: return motion.wayInside
        }
    }

    private func resting(_ visible: [BubblePart: BubblePose]) -> [BubblePart: BubblePose] {
        Dictionary(uniqueKeysWithValues: visible.map { ($0, $1.moved(by: -offset(of: $0))) })
    }

    private func visiblePoses(at time: Double) -> [BubblePart: BubblePose] {
        Dictionary(uniqueKeysWithValues: motion.ends.keys.compactMap { part in pose(of: part, at: time).map { (part, $0) } })
    }

    /// - Parameter time: Without a time, it is where it will rest.
    func pose(of part: BubblePart, at time: Double?) -> BubblePose? {
        guard let time else {
            return motion.ends[part]
        }
        guard var pose = motion.pose(of: part, at: time) else {
            return nil
        }
        if case .app(let id) = part, let carried, carried.load == .app(id) {
            pose.center = carried.middle
            return pose
        }
        return pose.moved(by: offset(of: part))
    }

    /// The icon of an app or an add button, without its name.
    func iconFrame(of part: BubblePart, at time: Double?) -> CGRect? {
        pose(of: part, at: time).map { Self.iconFrame($0) }
    }

    static func iconFrame(_ pose: BubblePose) -> CGRect {
        CGRect(origin: pose.center, size: .zero)
            .insetBy(dx: -pose.size / 2, dy: -pose.size / 2)
            .offsetBy(dx: 0, dy: -nameShift * pose.names)
    }

    /// The area that belongs to an element.
    func frame(of element: Element, at time: Double?) -> CGRect? {
        switch element {
        case .app(let id):
            return pose(of: .app(id), at: time).map { pose in
                CGRect(origin: pose.center, size: .zero).insetBy(dx: -layout.scale.cell.width / 2, dy: -layout.scale.cell.height / 2)
            }
        case .addButton(let id):
            return iconFrame(of: .addButton(id), at: time)?.insetBy(dx: -6, dy: -6)
        case .title(let id):
            guard let pose = pose(of: .title(id), at: time), let title = titles[id] else {
                return nil
            }
            let size = title.size(notes: pose.names)
            return CGRect(origin: pose.center, size: .zero).insetBy(dx: -size.width / 2 - 4, dy: -size.height / 2)
        case .menu(let id):
            return id.collectionID == nil ? nil : frame(of: .title(id), at: time).map { title in
                CGRect(x: title.maxX, y: title.minY, width: 22, height: 18)
            }
        case .bubble(let id):
            return pose(of: .home(id), at: time).map { pose in
                CGRect(origin: pose.center, size: .zero).insetBy(dx: -pose.size, dy: -pose.size)
            }
        }
    }

    /// What is under a point.
    func element(at point: CGPoint, time: Double) -> Element? {
        func isHit(_ element: Element) -> Bool {
            frame(of: element, at: time)?.contains(point) == true
        }
        if let app = content.apps.first(where: { isHit(.app($0.id)) }) {
            return .app(app.id)
        }
        for element in [Element.addButton, Element.title, Element.menu] {
            if let bubble = content.bubbles.first(where: { isHit(element($0.id)) }) {
                return element(bubble.id)
            }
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
    ///   - wobble: The time for the motion of its outline. The waves are as high as the user wants them.
    ///   - swelling: How much larger it is than usual.
    func cloud(of id: BubbleID, at time: Double, wobble: Double, swelling: Double = 0) -> BubbleCloud? {
        guard let home = disc(of: id, at: time, swelling: swelling), let seed = seeds[id] else {
            return nil
        }
        var cloud = BubbleCloud()
        cloud.seed = Float(seed)
        cloud.add(home, waves: waves(of: id, at: wobble))
        let groups = motion.branches[id] ?? []
        for group in groups {
            if let shared = disc(of: id, group: group, at: time, swelling: swelling / 2) {
                cloud.add(shared, waves: waves(of: id, group: group, at: wobble))
                cloud.connect(home, shared)
            }
        }
        // The ways to shared apps go behind everything that is not in this bubble.
        for other in bubbles where cloud.isStretched && other != id {
            for group in [nil] + (motion.branches[other] ?? []).filter({ !groups.contains($0) }) {
                if let disc = disc(of: other, group: group, at: time) {
                    cloud.cover(with: disc, waves: waves(of: other, group: group, at: wobble))
                }
            }
        }
        return cloud
    }

    /// The light that each bubble should have.
    func lights(from pointer: CGPoint?, at time: Double) -> [BubbleID: SIMD2<Double>] {
        var lights: [BubbleID: SIMD2<Double>] = [:]
        for id in bubbles {
            if let home = disc(of: id, at: time) {
                lights[id] = BubbleLight.goal(from: pointer.map { SIMD2($0) }, on: home)
            }
        }
        return lights
    }

    /// The home of a bubble, or the disc with the apps of a group that it shares.
    private func disc(of id: BubbleID, group: Int? = nil, at time: Double, swelling: Double = 0) -> BubbleLayout.Disc? {
        let pose = pose(of: group.map { .branch(id, group: $0) } ?? .home(id), at: time)
        return pose.flatMap { $0.size > 0 ? .init(center: $0.center, radius: $0.size + swelling) : nil }
    }

    private func waves(of id: BubbleID, group: Int? = nil, at time: Double) -> CloudWaves {
        let seed = seeds[id] ?? 0, motion = physics[group.map(BubbleDisc.shared) ?? .home(id)]
        return CloudWaves(seed: group.map { seed * 7 + Double($0) } ?? seed, time: time, strength: Motion[.wave].strength, motion)
    }
}
