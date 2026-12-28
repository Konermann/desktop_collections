import Foundation

/// Where apps and the ways between them are in the round picture. Apps of the same collection stand next to each other.
struct ActivityRing: Equatable {
    static let maximumApps = 14
    static let maximumLines = 40
    /// Between two collections, compared with the space of an app.
    private static let gap = 0.6

    struct Node: Equatable {
        let place: ActivityEvent.Place
        /// Clockwise from the top, in radians.
        let angle: Double
    }

    struct Line: Equatable {
        /// Positions in the list of nodes.
        let start: Int
        let end: Int
        let count: Int
    }

    /// A collection at the outside.
    struct Arc: Equatable {
        let collection: ActivityKey?
        let start: Double
        let end: Double
    }

    private(set) var nodes: [Node] = []
    private(set) var lines: [Line] = []
    private(set) var arcs: [Arc] = []

    init() {}

    /// - Parameter collections: In the order of the settings. Apps of other ones come last.
    init(ways: [ActivitySummary.Way], collections: [ActivityKey]) {
        var counts: [ActivityEvent.Place: Int] = [:]
        for way in ways {
            for place in way.places {
                counts[place, default: 0] += way.count
            }
        }
        let order = Dictionary(uniqueKeysWithValues: collections.enumerated().map { ($1, $0) })
        func group(_ place: ActivityEvent.Place) -> Int {
            place.collection.flatMap { order[$0] } ?? collections.count
        }
        let places = counts.keys.sorted { first, second in
            (counts[first] ?? 0, second.app.number) > (counts[second] ?? 0, first.app.number)
        }.prefix(Self.maximumApps).enumerated().sorted { first, second in
            (group(first.element), first.offset) < (group(second.element), second.offset)
        }.map(\.element)
        guard !places.isEmpty else {
            return
        }

        let groups = Dictionary(grouping: places, by: group).sorted { $0.key < $1.key }
        let gaps = groups.count > 1 ? Double(groups.count) * Self.gap : 0
        let step = 2 * Double.pi / (Double(places.count) + gaps)
        var angle = groups.count > 1 ? step * Self.gap / 2 : 0
        for (_, places) in groups {
            arcs.append(Arc(
                collection: places[0].collection.flatMap { order[$0] == nil ? nil : $0 },
                start: angle,
                end: angle + step * Double(places.count)
            ))
            for place in places {
                nodes.append(Node(place: place, angle: angle + step / 2))
                angle += step
            }
            angle += groups.count > 1 ? step * Self.gap : 0
        }

        let positions = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.place, $0) })
        lines = ways.compactMap { way -> Line? in
            let ends = way.places.compactMap { positions[$0] }.sorted()
            return ends.count == 2 ? Line(start: ends[0], end: ends[1], count: way.count) : nil
        }
        lines = Array(lines.sorted { ($0.count, $1.start, $1.end) > ($1.count, $0.start, $0.end) }.prefix(Self.maximumLines))
    }

    /// The other ends of all lines from here, the most used one first.
    func neighbors(of node: Int) -> [(node: Int, count: Int)] {
        lines.compactMap { line in
            line.start == node ? (line.end, line.count) : line.end == node ? (line.start, line.count) : nil
        }
    }
}
