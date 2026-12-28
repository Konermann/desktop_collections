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

    func moved(by way: SIMD2<Double>) -> BubblePose {
        var pose = self
        pose.center = center.moved(x: way.x, y: way.y)
        return pose
    }

    var gone: BubblePose {
        var pose = self
        pose.opacity = 0
        return pose
    }

    /// The same place in an area of another size.
    func stretched(from before: CGRect, to after: CGRect) -> BubblePose {
        var pose = self
        pose.center = CGPoint(x: center.x * after.width / before.width, y: center.y * after.height / before.height)
        return pose
    }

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

    /// Whether nobody would see a difference.
    fileprivate func isNearly(_ other: BubblePose) -> Bool {
        center.distance(to: other.center) < 0.01 && abs(size - other.size) < 0.01 && opacity == other.opacity && names == other.names
    }
}

/// Takes every part smoothly from where it is to where it should be, if the apps or the page change.
struct BubbleMotion {
    /// How long everything is on its way, in seconds.
    var duration = Motion[.place].time

    private var starts: [BubblePart: BubblePose] = [:]
    private(set) var ends: [BubblePart: BubblePose] = [:] {
        didSet {
            branches = [:]
            for case .branch(let id, let group) in ends.keys {
                branches[id, default: []].append(group)
            }
        }
    }
    /// The shared apps that each bubble reaches out to.
    private(set) var branches: [BubbleID: [Int]] = [:]
    private var startTime = -Double.infinity

    func isMoving(at time: Double) -> Bool {
        time - startTime < duration
    }

    func pose(of part: BubblePart, at time: Double) -> BubblePose? {
        guard let end = ends[part] else {
            return nil
        }
        if isMoving(at: time), let start = starts[part] {
            return start.moved(toward: end, by: Smootherstep.value((time - startTime) / duration))
        }
        return end
    }

    /// - Parameters:
    ///   - starts: Where everything is now. Without them, everything is at its new place at once.
    ///   - entrance: Where a new part starts. Gets the starts of the parts before it.
    ///   - exit: Where a part goes that is no longer there.
    mutating func move(
        to new: [BubblePart: BubblePose],
        at time: Double,
        from starts: [BubblePart: BubblePose]?,
        entrance: (BubblePart, BubblePose, [BubblePart: BubblePose]) -> BubblePose,
        exit: (BubblePart, BubblePose) -> BubblePose
    ) {
        guard var starts else {
            (self.starts, ends, startTime) = ([:], new, -.infinity)
            return
        }
        var ends = new
        for (part, pose) in starts where new[part] == nil && pose.opacity > 0 {
            ends[part] = exit(part, pose)
        }
        // Apps come out of their bubble, so its parts have to be known first.
        for part in new.keys.sorted(by: { $0.depth < $1.depth }) where starts[part] == nil {
            starts[part] = new[part].map { entrance(part, $0, starts) }
        }
        let isThere = ends.allSatisfy { part, end in starts[part].map(end.isNearly) ?? true }
        (self.starts, self.ends, startTime) = (starts, ends, isThere ? -.infinity : time)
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
