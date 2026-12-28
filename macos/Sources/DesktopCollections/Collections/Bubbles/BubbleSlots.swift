import Foundation

/// Where bubbles start before they push each other into their final places.
enum BubbleSlots {
    /// Several arrangements to start with, because none is the best one for every number of bubbles and every area.
    /// All of them go from left to right, but bubbles that share apps are neighbors.
    /// - Parameter groups: Bubbles that share apps.
    static func starts(count: Int, groups: [[Int]], in size: CGSize) -> [[CGPoint]] {
        guard count > 0 else {
            return [[]]
        }
        let start = [2, 1, 3].filter { $0 == 1 || $0 < count }.map { rows(min($0, count), count: count, in: size) }
        return (start + [wave(count: count, in: size)]).map { assigned($0, groups: groups) }
    }

    /// Gives neighboring places to bubbles that share apps.
    private static func assigned(_ places: [CGPoint], groups: [[Int]]) -> [CGPoint] {
        let count = places.count
        guard count > 2, !groups.isEmpty else {
            return places
        }
        let unit = places[0].distance(to: places[1])
        func cost(_ order: [Int]) -> Double {
            // The first ones matter most, because everybody starts to read there.
            order.indices.reduce(distance(of: groups, order.map { places[$0] }, unit: unit)) { cost, index in
                cost + 0.16 * Double(abs(order[index] - index)) / Double(index + 1)
            }
        }
        /// The same arrangement seen in a mirror, which exchanging two at a time does not find.
        func mirrored(_ order: [Int]) -> [Int] {
            let width = (places.map(\.x).min() ?? 0) + (places.map(\.x).max() ?? 0)
            return order.map { place in
                let wanted = CGPoint(x: width - places[place].x, y: places[place].y)
                return places.firstIndex { $0.distance(to: wanted) < 1 } ?? place
            }
        }
        let best = improved(count: count, cost: cost)
        let mirror = mirrored(best)
        let isPermutation = Set(mirror).count == count
        return (isPermutation && cost(mirror) < cost(best) ? mirror : best).map { places[$0] }
    }

    /// Exchanges as few bubbles as possible so that those that share apps are neighbors.
    static func exchanged(_ places: [CGPoint], groups: [[Int]], in size: CGSize) -> [CGPoint] {
        let unit = (size.width * size.height / Double(max(places.count, 1))).squareRoot()
        let order = improved(count: places.count) { order in
            let moved = order.indices.filter { order[$0] != $0 }.count
            return 0.4 * Double(moved) + distance(of: groups, order.map { places[$0] }, unit: unit)
        }
        return order.map { places[$0] }
    }

    /// How far bubbles are away from each other that share apps.
    private static func distance(of groups: [[Int]], _ places: [CGPoint], unit: Double) -> Double {
        var sum = 0.0
        for group in groups {
            for (position, first) in group.enumerated() {
                for second in group[(position + 1)...] {
                    // Next to each other is better than below each other, because there is more room to the sides.
                    let x = (places[first].x - places[second].x) / unit
                    let y = (places[first].y - places[second].y) / unit * 1.7
                    sum += x * x + y * y
                }
            }
        }
        return sum
    }

    /// Exchanges the two that help most, until no exchange helps any more.
    private static func improved(count: Int, cost: ([Int]) -> Double) -> [Int] {
        var best = Array(0..<count)
        var bestCost = cost(best)
        while true {
            var better: [Int]?
            for first in 0..<count {
                for second in (first + 1)..<max(count, first + 1) {
                    var order = best
                    order.swapAt(first, second)
                    let newCost = cost(order)
                    if newCost < bestCost - 1e-9 {
                        bestCost = newCost
                        better = order
                    }
                }
            }
            guard let better else {
                return best
            }
            best = better
        }
    }

    /// A new bubble starts where most space is.
    static func filled(_ places: [CGPoint?], with slots: [CGPoint]) -> [CGPoint] {
        var known = places.compactMap { $0 }
        return places.map { place in
            if let place {
                return place
            }
            func space(_ slot: CGPoint) -> Double {
                known.map { $0.distance(to: slot) }.min() ?? 0
            }
            let widest = slots.max { space($0) < space($1) } ?? .zero
            known.append(widest)
            return widest
        }
    }

    private static func rows(_ rows: Int, count: Int, in size: CGSize) -> [CGPoint] {
        let width = size.width / Double((count + rows - 1) / rows)
        var places: [CGPoint] = []
        for row in 0..<rows {
            let inRow = (count - places.count + rows - row - 1) / (rows - row)
            for column in 0..<inRow {
                places.append(CGPoint(
                    x: size.width / 2 + (Double(column) - Double(inRow - 1) / 2) * width,
                    y: size.height * (Double(row) + 0.5) / Double(rows)
                ))
            }
        }
        return places
    }

    /// One row that goes up and down, which leaves room for larger bubbles.
    private static func wave(count: Int, in size: CGSize) -> [CGPoint] {
        (0..<count).map { index in
            CGPoint(
                x: size.width * (Double(index) + 0.5) / Double(count),
                y: size.height * (index.isMultiple(of: 2) ? 0.28 : 0.72)
            )
        }
    }
}
