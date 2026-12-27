import Foundation

/// Moves discs until none is where it should not be.
struct DiscSolver {
    struct Area {
        var size: CGSize
        /// Parts of it that are not free.
        var obstacles: [CGRect] = []
    }

    private struct Node {
        var center: CGPoint
        var radius: Double
        var bubbles: Set<Int>
        /// Where a home would like to be. Nothing for shared apps.
        var start: CGPoint?
    }

    private static let steps = 600

    private let area: Area
    private let scale: BubbleLayout.Scale
    private var nodes: [Node] = []
    /// For every pair of discs, whether one is the home of a bubble that the other one is a part of.
    private var belongTogether: [Bool] = []
    /// How large the discs are at the moment, as a part of their real size.
    private var growth = 1.0
    private(set) var strain = 0.0
    private(set) var distanceToShared = 0.0

    init(area: Area, scale: BubbleLayout.Scale) {
        self.area = area
        self.scale = scale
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

    mutating func addHome(radius: Double, at center: CGPoint, bubble: Int) {
        nodes.append(Node(center: center, radius: radius, bubbles: [bubble], start: center))
    }

    mutating func addGroup(radius: Double, of bubbles: [Int], order: Int) {
        let homes = bubbles.map { nodes[$0].center }
        // Not exactly in the middle, so that it can leave another disc to one side.
        let center = CGPoint(
            x: homes.map(\.x).reduce(0, +) / Double(homes.count) + (order.isMultiple(of: 3) ? 2 : -2),
            y: homes.map(\.y).reduce(0, +) / Double(homes.count) + (order.isMultiple(of: 2) ? 3 : -3)
        )
        nodes.append(Node(center: center, radius: radius, bubbles: Set(bubbles), start: nil))
    }

    /// - Parameter growing: The discs start small, so that they can still pass each other.
    mutating func solve(growing: Bool) {
        belongTogether = nodes.flatMap { first in
            nodes.map { second in
                (first.start != nil) != (second.start != nil) && !first.bubbles.isDisjoint(with: second.bubbles)
            }
        }
        if growing {
            // Slightly up and down, so that discs that do not fit next to each other leave the row.
            for index in nodes.indices where nodes[index].start != nil {
                nodes[index].center.y += index.isMultiple(of: 2) ? 2 : -2
            }
        }
        for step in 0..<Self.steps {
            let progress = Double(step) / Double(Self.steps)
            growth = growing ? min(0.5 + progress * 1.2, 1) : 1
            pullToStart(0.05 * max(0, 1 - progress * 1.6))
            // In the end, only the distances count that keep apps out of the wrong bubble.
            let pull = 0.25 * max(0, min(1, (1 - progress) * 5 - 0.4))
            for first in nodes.indices {
                for second in nodes.indices where second > first {
                    correct(first, second, pull: pull)
                }
            }
            if progress < 0.9 {
                center(0.08)
            }
            keepInside()
        }
        measure()
    }

    private mutating func pullToStart(_ strength: Double) {
        for index in nodes.indices {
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
        // The smaller one moves more.
        let share = nodes[second].radius / (nodes[first].radius + nodes[second].radius)
        let move = shortage * (shortage > 0 ? 0.5 : pull)
        nodes[first].center.x -= x * move * share
        nodes[first].center.y -= y * move * share
        nodes[second].center.x += x * move * (1 - share)
        nodes[second].center.y += y * move * (1 - share)
    }

    private mutating func keepInside() {
        for index in nodes.indices {
            let radius = nodes[index].radius * growth + scale.margin
            var center = nodes[index].center
            for obstacle in area.obstacles {
                let nearest = obstacle.nearest(to: center)
                let distance = center.distance(to: nearest)
                if distance < radius, distance > 0 {
                    center.x += (center.x - nearest.x) / distance * (radius - distance)
                    center.y += (center.y - nearest.y) / distance * (radius - distance)
                }
            }
            nodes[index].center = CGPoint(
                x: min(max(center.x, radius), max(area.size.width - radius, area.size.width / 2)),
                y: min(max(center.y, radius), max(area.size.height - radius, area.size.height / 2))
            )
        }
    }

    /// Goes a part of the way to the same space on all sides.
    private mutating func center(_ part: Double) {
        let left = nodes.map { $0.center.x - $0.radius * growth }.min() ?? 0
        let right = nodes.map { $0.center.x + $0.radius * growth }.max() ?? 0
        let top = nodes.map { $0.center.y - $0.radius * growth }.min() ?? 0
        let bottom = nodes.map { $0.center.y + $0.radius * growth }.max() ?? 0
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
    }
}

private extension CGRect {
    func nearest(to point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, minX), maxX), y: min(max(point.y, minY), maxY))
    }
}
