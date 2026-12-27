import Foundation

/// A part of the bubbles that moves on its own.
enum BubblePart: Hashable {
    case home(BubbleID)
    /// The part of a bubble around apps that it shares with others.
    case branch(BubbleID, group: Int)
    case title(BubbleID)
    case addButton(BubbleID)
    case app(String)
}

struct BubblePose: Equatable {
    var center: CGPoint
    /// A radius for discs, the length of a side for icons.
    var size: Double
    var opacity = 1.0
    /// How visible the name of an app is, or the note below the name of a bubble.
    var names = 1.0

    fileprivate func moved(toward end: BubblePose, by progress: Double) -> BubblePose {
        func between(_ start: Double, _ end: Double) -> Double {
            start + (end - start) * progress
        }
        return BubblePose(
            center: CGPoint(x: between(center.x, end.center.x), y: between(center.y, end.center.y)),
            size: between(size, end.size),
            opacity: between(opacity, end.opacity),
            names: between(names, end.names)
        )
    }
}

/// Takes every part smoothly from where it is to where it should be.
struct BubbleMotion {
    static let duration = 0.55

    private var starts: [BubblePart: BubblePose] = [:]
    private(set) var ends: [BubblePart: BubblePose] = [:]
    private var startTime = -Double.infinity
    /// Parts that follow the pointer, and how far.
    private var dragged: (parts: Set<BubblePart>, way: CGSize)?

    func isMoving(at time: Double) -> Bool {
        time - startTime < Self.duration
    }

    /// Everything that is visible, or still on its way out.
    func parts(at time: Double) -> [BubblePart] {
        isMoving(at: time) ? Array(ends.keys) : ends.filter { $0.value.opacity > 0 }.map(\.key)
    }

    func pose(of part: BubblePart, at time: Double) -> BubblePose? {
        guard let end = ends[part] else {
            return nil
        }
        var pose = end
        if isMoving(at: time), let start = starts[part] {
            pose = start.moved(toward: end, by: Smootherstep.value((time - startTime) / Self.duration))
        }
        if let dragged, dragged.parts.contains(part) {
            pose.center = pose.center.moved(x: dragged.way.width, y: dragged.way.height)
        }
        return pose
    }

    /// - Parameters:
    ///   - time: Without a time, everything is there at once.
    ///   - stretch: How much the area has grown, which everything follows at once.
    ///   - entrance: Where a new part starts. Gets the starts of the parts before it.
    ///   - exit: Where a part goes that is no longer there.
    mutating func move(
        to new: [BubblePart: BubblePose],
        at time: Double?,
        stretch: CGSize,
        entrance: (BubblePart, BubblePose, [BubblePart: BubblePose]) -> BubblePose,
        exit: (BubblePart, BubblePose) -> BubblePose
    ) {
        guard let time else {
            (starts, ends, startTime, dragged) = ([:], new, -.infinity, nil)
            return
        }
        var starts = current(at: time)
        for part in starts.keys {
            starts[part]?.center.x *= stretch.width
            starts[part]?.center.y *= stretch.height
        }
        var ends = new
        for (part, pose) in starts where new[part] == nil && pose.opacity > 0 {
            ends[part] = exit(part, pose)
        }
        // Apps come out of their bubble, so its parts have to be known first.
        for part in new.keys.sorted(by: { $0.depth < $1.depth }) where starts[part] == nil {
            starts[part] = new[part].map { entrance(part, $0, starts) }
        }
        (self.starts, self.ends, startTime, dragged) = (starts, ends, time, nil)
    }

    /// Lets parts follow the pointer.
    mutating func drag(_ parts: Set<BubblePart>, by way: CGSize) {
        dragged = (parts, way)
    }

    /// The dragged parts go back from where they are.
    mutating func endDrag(at time: Double?) {
        guard dragged != nil else {
            return
        }
        starts = time.map(current) ?? [:]
        startTime = time ?? -.infinity
        dragged = nil
    }

    private func current(at time: Double) -> [BubblePart: BubblePose] {
        Dictionary(uniqueKeysWithValues: ends.keys.compactMap { part in pose(of: part, at: time).map { (part, $0) } })
    }
}

private extension BubblePart {
    /// Parts with a lower number do not depend on the others.
    var depth: Int {
        switch self {
        case .home: 0
        case .branch, .title, .addButton: 1
        case .app: 2
        }
    }
}
