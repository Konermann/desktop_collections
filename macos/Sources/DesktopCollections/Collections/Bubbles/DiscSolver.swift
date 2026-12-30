import Foundation

/// Moves discs until none is where it should not be.
struct DiscSolver {
    struct Area: Equatable {
        var size: CGSize
        /// Parts of it that are not free.
        var obstacles: [CGRect] = []

        /// The place for a disc that is closest to a point.
        func nearest(to point: CGPoint, radius: Double) -> CGPoint {
            var center = inside(point, radius: radius)
            for obstacle in obstacles {
                let nearest = obstacle.nearest(to: center)
                let distance = center.distance(to: nearest)
                guard distance < radius else {
                    continue
                }
                // Obstacles are at the lower edge. A disc fits above them or beside them.
                let above = min(max(obstacle.minY - center.y, 0), radius)
                let beside = (radius * radius - above * above).squareRoot()
                let way = (radius - distance) / max(distance, 1e-6)
                let places = [
                    center.moved(x: (center.x - nearest.x) * way, y: (center.y - nearest.y) * way),
                    CGPoint(x: center.x, y: obstacle.minY - radius),
                    CGPoint(x: obstacle.minX - beside, y: center.y),
                    CGPoint(x: obstacle.maxX + beside, y: center.y)
                ].filter { place in
                    obstacle.nearest(to: place).distance(to: place) > radius - 0.01 &&
                        inside(place, radius: radius).distance(to: place) < 0.01
                }
                center = places.min { point.distance(to: $0) < point.distance(to: $1) } ?? center
            }
            return center
        }

        private func inside(_ point: CGPoint, radius: Double) -> CGPoint {
            CGPoint(
                x: min(max(point.x, radius), max(size.width - radius, size.width / 2)),
                y: min(max(point.y, radius), max(size.height - radius, size.height / 2))
            )
        }
    }

    /// Which homes stay exactly where they are.
    enum Held: Equatable {
        case none, all
        case one(Int)
    }

    /// Only numbers, because all of them are needed hundreds of times.
    private struct Node {
        var center: CGPoint
        var radius: Double
        /// Where a home would like to be. Nothing for shared apps.
        var start: CGPoint?
        /// Nobody has chosen its place, so it makes way for the others.
        var isNew = false
    }

    private static let steps = 600
    /// How many places are tried for a disc.
    private static let columns = 32
    private static let rows = 18

    private let area: Area
    private let scale: BubbleLayout.Scale
    /// Whether somebody has chosen the places. Then, homes only move to make room, and shared apps come to them.
    /// Otherwise, bubbles that share apps attract each other, and there is the same space on all sides.
    private let isFree: Bool
    private let held: Held
    /// Whether a connection may cover other bubbles if there is no way past them.
    private let mayCross: Bool
    private var nodes: [Node] = []
    /// The bubbles that each disc is a part of.
    private var members: [Set<Int>] = []
    /// For every pair of discs, whether one is the home of a bubble that the other one is a part of.
    private var belongTogether: [Bool] = []
    /// Every home with a disc that it shares, and the discs of other bubbles. The way between the two goes past those.
    private var connections: [(home: Int, shared: Int, others: [Int])] = []
    /// How large the discs are at the moment, as a part of their real size.
    private var growth = 1.0
    private(set) var strain = 0.0
    private(set) var distanceToShared = 0.0
    /// How deep a connection covers a disc of another bubble.
    private(set) var crossing = 0.0

    init(area: Area, scale: BubbleLayout.Scale, isFree: Bool = false, held: Held = .none, mayCross: Bool = false) {
        self.area = area
        self.scale = scale
        self.isFree = isFree
        self.held = held
        self.mayCross = mayCross
    }

    /// Whether there is any hope for discs of these sizes. Discs never fill an area completely.
    func canHold(_ radii: [Double]) -> Bool {
        let discs = radii.map { .pi * ($0 + scale.gap / 2) * ($0 + scale.gap / 2) }.reduce(0, +)
        let border = scale.gap - 2 * scale.margin
        return discs < 0.85 * max(area.size.width + border, 0) * max(area.size.height + border, 0)
    }

    var centers: [CGPoint] {
        nodes.map(\.center)
    }

    /// - Parameter places: Homes without a place come where most space is.
    mutating func addHomes(radii: [Double], at places: [CGPoint?]) {
        let nowhere = CGPoint(x: Double.infinity, y: .infinity)
        for (index, radius) in radii.enumerated() {
            let place = places[index]
            nodes.append(Node(center: place ?? nowhere, radius: radius, start: place ?? nowhere, isNew: place == nil))
            members.append([index])
        }
        for index in nodes.indices where nodes[index].isNew {
            let place = gap(for: nodes[index].radius, between: [])
            nodes[index].center = place
            nodes[index].start = place
        }
    }

    mutating func addGroup(radius: Double, of bubbles: [Int], order: Int) {
        let homes = bubbles.map { nodes[$0].center }
        let count = CGFloat(homes.count)
        // Not exactly in the middle, so that it can leave another disc to one side.
        let aside = CGVector(dx: order.isMultiple(of: 3) ? 2 : -2, dy: order.isMultiple(of: 2) ? 3 : -3)
        let middle = CGPoint(
            x: homes.map(\.x).reduce(0, +) / count + aside.dx,
            y: homes.map(\.y).reduce(0, +) / count + aside.dy
        )
        nodes.append(Node(center: isFree ? gap(for: radius, between: bubbles) : middle, radius: radius, start: nil))
        members.append(Set(bubbles))
    }

    /// Where a disc fits best between homes that should stay where they are.
    /// - Parameter bubbles: The homes that it has to touch. Without any, it stays away from all of them.
    private func gap(for radius: Double, between bubbles: [Int]) -> CGPoint {
        var best = (place: CGPoint.zero, cost: Double.infinity)
        let homes = bubbles.map { (home: disc($0), others: others(than: $0).map(disc)) }
        for index in 0..<(Self.columns * Self.rows) {
            let point = CGPoint(
                x: area.size.width * (Double(index % Self.columns) + 0.5) / Double(Self.columns),
                y: area.size.height * (Double(index / Self.columns) + 0.5) / Double(Self.rows)
            )
            let place = area.nearest(to: point, radius: radius + scale.margin)
            var cost = 0.0, space = Double.infinity
            for (number, node) in nodes.enumerated() {
                let free = node.center.distance(to: place) - node.radius - radius
                space = min(space, free)
                // It has to touch its own homes, and may not cover the others.
                cost += bubbles.contains(number) ? max(free + scale.sink, -2 * (free + scale.sink)) : 4 * max(scale.gap - free, 0)
            }
            if bubbles.isEmpty, cost == 0 {
                cost = -space
            }
            for (home, others) in homes where cost < best.cost {
                if let connection = Connection(from: home, to: .init(center: place, radius: radius)) {
                    cost = others.reduce(cost) { $0 + 2 * max(connection.crossing($1).depth + scale.gap, 0) }
                }
            }
            if cost < best.cost {
                best = (place, cost)
            }
        }
        return best.place
    }

    /// - Parameter growing: The discs start small, so that they can still pass each other.
    mutating func solve(growing: Bool) {
        belongTogether = nodes.indices.flatMap { first in
            nodes.indices.map { second in
                (nodes[first].start != nil) != (nodes[second].start != nil) && !members[first].isDisjoint(with: members[second])
            }
        }
        for shared in nodes.indices where isFree && nodes[shared].start == nil {
            for home in members[shared].sorted() {
                connections.append((home, shared, others(than: home)))
            }
        }
        let pairs = nodes.indices.flatMap { first in
            nodes.indices.filter { $0 > first && !(isHeld(first) && isHeld($0)) }.map { (first, $0) }
        }
        if growing {
            // Slightly up and down, so that discs that do not fit next to each other leave the row.
            for index in nodes.indices where nodes[index].start != nil {
                nodes[index].center.y += index.isMultiple(of: 2) ? 2 : -2
            }
        }
        // Between chosen places, shared apps do not push others aside on their way.
        let attraction = isFree ? 0.02 : 0.25
        for step in 0..<Self.steps {
            let progress = Double(step) / Double(Self.steps)
            growth = growing ? min(0.5 + progress * 1.2, 1) : 1
            pullToStart(0.05 * max(0, 1 - progress * 1.6))
            // In the end, only the distances count that keep apps out of the wrong bubble.
            let fading = max(0, min(1, (1 - progress) * 5 - 0.4))
            for (first, second) in pairs {
                correct(first, second, pull: attraction * fading)
            }
            for (home, shared, others) in connections {
                for other in others {
                    keepClear(home, shared, other, strength: mayCross ? fading : 1)
                }
            }
            if !isFree, progress < 0.9 {
                center(0.08)
            }
            keepInside()
        }
        measure()
    }

    /// A disc as large as it is at the moment.
    private func disc(_ index: Int) -> BubbleLayout.Disc {
        .init(center: nodes[index].center, radius: nodes[index].radius * growth)
    }

    /// The discs that a bubble is not a part of.
    private func others(than bubble: Int) -> [Int] {
        nodes.indices.filter { !members[$0].contains(bubble) }
    }

    private func isHeld(_ index: Int) -> Bool {
        switch held {
        case .none: false
        case .all: nodes[index].start != nil && !nodes[index].isNew
        case .one(let home): index == home
        }
    }

    private mutating func pullToStart(_ strength: Double) {
        for index in nodes.indices where !isHeld(index) {
            if let start = nodes[index].start {
                nodes[index].center.x += (start.x - nodes[index].center.x) * strength
                nodes[index].center.y += (start.y - nodes[index].center.y) * strength
            }
        }
    }

    /// How much two discs have to move apart. Less than 0 if they should come closer.
    private func shortage(_ first: Int, _ second: Int) -> Double {
        let radii = (nodes[first].radius + nodes[second].radius) * growth
        let distance = nodes[first].center.distance(to: nodes[second].center)
        return belongTogether[first * nodes.count + second]
            ? radii - scale.sink - distance
            : max(radii + scale.gap - distance, 0)
    }

    private mutating func correct(_ first: Int, _ second: Int, pull: Double) {
        let shortage = shortage(first, second)
        guard shortage != 0 else {
            return
        }
        var x = nodes[second].center.x - nodes[first].center.x
        var y = nodes[second].center.y - nodes[first].center.y
        let length = max((x * x + y * y).squareRoot(), 1e-6)
        x /= length
        y /= length
        // The smaller one moves more. Homes come before shared apps, so the first one is the home that attracts the other.
        let share = nodes[second].radius / (nodes[first].radius + nodes[second].radius)
        let firstShare = isHeld(first) || isFree && shortage < 0 ? 0 : isHeld(second) ? 1 : share
        let secondShare = isHeld(second) ? 0 : 1 - firstShare
        let move = shortage * (shortage > 0 ? 0.5 : pull)
        nodes[first].center.x -= x * move * firstShare
        nodes[first].center.y -= y * move * firstShare
        nodes[second].center.x += x * move * secondShare
        nodes[second].center.y += y * move * secondShare
    }

    /// Moves another disc and the connection between a home and a shared disc apart. Each one stays on its side.
    private mutating func keepClear(_ home: Int, _ shared: Int, _ other: Int, strength: Double) {
        guard let crossing = Connection(from: disc(home), to: disc(shared))?.crossing(disc(other)),
              crossing.depth + scale.gap > 0 else {
            return
        }
        // The smaller ones move more, and an end of the connection only as far as the other disc is close to it.
        let toShared = crossing.part, toHome = 1 - toShared
        let homeShare = isHeld(home) ? 0 : toHome / nodes[home].radius
        let sharedShare = toShared / nodes[shared].radius
        let otherShare = isHeld(other) ? 0 : 1 / nodes[other].radius
        let sum = homeShare * max(toHome, 0.25) + sharedShare * max(toShared, 0.25) + otherShare
        guard sum > 0 else {
            return
        }
        let move = (crossing.depth + scale.gap) * 0.5 * strength / sum
        nodes[home].center = nodes[home].center.moved(x: -crossing.x * move * homeShare, y: -crossing.y * move * homeShare)
        nodes[shared].center = nodes[shared].center.moved(x: -crossing.x * move * sharedShare, y: -crossing.y * move * sharedShare)
        nodes[other].center = nodes[other].center.moved(x: crossing.x * move * otherShare, y: crossing.y * move * otherShare)
    }

    private mutating func keepInside() {
        for index in nodes.indices where !isHeld(index) {
            nodes[index].center = area.nearest(to: nodes[index].center, radius: nodes[index].radius * growth + scale.margin)
        }
    }

    /// Goes a part of the way to the same space on all sides.
    private mutating func center(_ part: Double) {
        var (left, right, top, bottom) = (Double.infinity, -Double.infinity, Double.infinity, -Double.infinity)
        for node in nodes {
            let radius = node.radius * growth
            left = min(left, node.center.x - radius)
            right = max(right, node.center.x + radius)
            top = min(top, node.center.y - radius)
            bottom = max(bottom, node.center.y + radius)
        }
        for index in nodes.indices {
            nodes[index].center.x += (area.size.width - left - right) / 2 * part
            nodes[index].center.y += (area.size.height - top - bottom) / 2 * part
        }
    }

    private mutating func measure() {
        for first in nodes.indices {
            let center = nodes[first].center
            let radius = nodes[first].radius + scale.margin
            strain = max(
                strain, radius - center.x, radius - center.y,
                center.x + radius - area.size.width, center.y + radius - area.size.height
            )
            for obstacle in area.obstacles {
                strain = max(strain, radius - center.distance(to: obstacle.nearest(to: center)))
            }
            for second in nodes.indices where second > first {
                let shortage = shortage(first, second)
                strain = max(strain, shortage)
                distanceToShared = max(distanceToShared, -shortage)
            }
        }
        for (home, shared, others) in connections {
            if let connection = Connection(from: disc(home), to: disc(shared)) {
                crossing = others.reduce(crossing) { max($0, connection.crossing(disc($1)).depth) }
            }
        }
    }
}

/// The narrow part of a bubble between its home and apps that it shares, if both are too far apart to touch.
private struct Connection {
    struct Crossing {
        /// How deep it covers another disc. Less than 0 if there is space between them.
        var depth: Double
        /// Where that is, as a part of the way.
        var part: Double
        /// The direction from there to the other disc, with a length of 1.
        var x: Double
        var y: Double
    }

    private let start: CGPoint
    private let x: Double
    private let y: Double
    private let length: Double
    /// Half of its width. It is as narrow as `BubbleCloud` draws it between discs that are far apart.
    private let thickness: Double

    init?(from home: BubbleLayout.Disc, to shared: BubbleLayout.Disc) {
        start = home.center
        x = shared.center.x - start.x
        y = shared.center.y - start.y
        length = (x * x + y * y).squareRoot()
        thickness = min(home.radius, shared.radius) / 2
        guard length > home.radius + shared.radius else {
            return nil
        }
    }

    func crossing(_ other: BubbleLayout.Disc) -> Crossing {
        let toOther = (x: other.center.x - start.x, y: other.center.y - start.y)
        let part = min(max((toOther.x * x + toOther.y * y) / (length * length), 0), 1)
        let way = (x: toOther.x - x * part, y: toOther.y - y * part)
        let distance = (way.x * way.x + way.y * way.y).squareRoot()
        let depth = other.radius + thickness - distance
        // A disc exactly in the middle of the way goes to one side.
        return distance > 1e-6
            ? Crossing(depth: depth, part: part, x: way.x / distance, y: way.y / distance)
            : Crossing(depth: depth, part: part, x: -y / length, y: x / length)
    }
}

private extension CGRect {
    func nearest(to point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, minX), maxX), y: min(max(point.y, minY), maxY))
    }
}
