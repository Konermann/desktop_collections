import Foundation

/// Arranges bubbles so that every app is inside exactly the bubbles it belongs to.
///
/// Each bubble has a home: a disc with its name, the apps that only it has, and the button that adds more. Apps that
/// several bubbles share get a disc of their own, which touches all of these homes. The outline of a bubble goes
/// around its home and all discs that it shares.
///
/// Both apps arrange them in the same way, which `shared/fixtures/bubble-cases.json` makes sure of.
struct BubbleLayout {
    struct Bubble: Equatable {
        /// The size of its name, with everything that stands next to it.
        var title: CGSize
        /// The size of the note below the name, which disappears when there is little space.
        var note = CGSize.zero
        /// Bubbles with the same number share this app.
        var apps: [Int]
        var hasAddButton = true
    }

    struct Disc: Equatable {
        var center: CGPoint
        var radius: Double
    }

    /// Apps that are in the same bubbles.
    struct Group {
        var bubbles: [Int]
        var apps: [Int]
        var disc = Disc(center: .zero, radius: 0)
    }

    /// How large icons are, and how much space is around them.
    struct Scale: Equatable {
        var icon: Double
        /// Between the apps and the outline of a disc.
        var padding: Double
        /// Between bubbles that share nothing.
        var gap: Double
        var showsNames: Bool

        /// Between a disc and the edge, because the outline is soft and moves.
        var margin: Double {
            gap * 0.78
        }

        /// How deep shared apps reach into the homes that they touch. The rest keeps the outline away from what is there.
        var sink: Double {
            max(min(padding, 12) - 4, 0)
        }

        var showsNotes: Bool {
            icon >= 30
        }

        /// How much space an app takes, with everything around it. The most honest number for how large a scale is.
        var appSize: Double {
            cell.height + padding
        }

        var cell: CGSize {
            showsNames
                ? CGSize(width: max(icon * 1.5, 58), height: icon + 21)
                : CGSize(width: icon * 1.24, height: icon * 1.24)
        }

        /// This one and the smaller ones, as long as names do not disappear.
        /// - Parameter part: How much smaller the apps may get.
        func andSmaller(downTo part: Double = 0) -> [Scale] {
            Self.all.drop { $0 != self }.filter { $0.showsNames == showsNames && $0.appSize > appSize * part }
        }

        /// From generous to tight. The first one that fits is used.
        static let all = [
            Scale(icon: 48, padding: 26, gap: 18, showsNames: true),
            Scale(icon: 48, padding: 20, gap: 18, showsNames: true),
            Scale(icon: 45, padding: 17, gap: 18, showsNames: true),
            Scale(icon: 42, padding: 15, gap: 18, showsNames: true),
            Scale(icon: 39, padding: 13, gap: 17, showsNames: true),
            Scale(icon: 36, padding: 11, gap: 16, showsNames: true),
            Scale(icon: 33, padding: 10, gap: 16, showsNames: true),
            Scale(icon: 34, padding: 10, gap: 16, showsNames: false),
            Scale(icon: 30, padding: 9, gap: 15, showsNames: false),
            Scale(icon: 26, padding: 8, gap: 14, showsNames: false),
            Scale(icon: 22, padding: 7, gap: 12, showsNames: false),
            Scale(icon: 18, padding: 6, gap: 10, showsNames: false),
            Scale(icon: 16, padding: 4, gap: 8, showsNames: false)
        ]
    }

    /// Two discs may overlap this much without anybody seeing it.
    private static let tolerance = 2.5
    /// From here on, it looks as if there was not enough room.
    private static let crowding = 10.0
    /// A bubble may end up this far away from its place, and from where somebody has let go of it. Otherwise, smaller
    /// icons are better.
    private static let longestWay = 40.0
    /// Bubbles may move this far for larger icons, and as far as they grow by that.
    private static let shortWay = 16.0
    /// Apps may get this much smaller, so that the way between two bubbles that share apps does not go across another one.
    private static let sizeForConnections = 0.8
    /// Apps may be slightly larger than before if the window gets a bit smaller, but never as large as in the next scale.
    private static let sizeTolerance = 1.06

    private var bubbles: [Bubble] = []
    private var area = DiscSolver.Area(size: .zero)
    private(set) var scale = Scale.all[0]
    private(set) var homes: [Disc] = []
    private(set) var groups: [Group] = []
    /// The middle of each name, add button and app.
    private(set) var titles: [CGPoint] = []
    private(set) var addButtons: [CGPoint?] = []
    private(set) var apps: [Int: CGPoint] = [:]
    /// How much discs overlap that should not.
    private(set) var strain = 0.0
    /// The longest way from a home to apps that it shares.
    private(set) var distanceToShared = 0.0
    /// How deep the way from a home to such apps covers another bubble.
    private(set) var crossing = 0.0

    /// - Parameters:
    ///   - obstacles: Parts of the area that are not free.
    ///   - places: Where the homes are now. They stay close to it if everything still fits there.
    ///   - appSize: If somebody has chosen these places, how large apps were then. They only get smaller if it is too tight.
    ///     A home without a place comes into a gap between the others.
    init(
        _ bubbles: [Bubble], in size: CGSize, beside obstacles: [CGRect] = [], near places: [CGPoint?] = [], appSize: Double? = nil
    ) {
        let groups = Self.groups(of: bubbles)
        let area = DiscSolver.Area(size: size, obstacles: obstacles)
        let starts = BubbleSlots.starts(count: bubbles.count, groups: groups.map(\.bubbles), in: size)
        if let appSize, places.count == bubbles.count {
            func arranged(growing: Bool) -> Self {
                Self.largest(bubbles, groups, from: places, growing: growing, isFree: true, in: area, upTo: appSize)
            }
            // They push each other away. If icons get much smaller by that, they pass each other.
            self = arranged(growing: false)
            if isTight || scale.appSize < appSize * 0.72 {
                let mixed = arranged(growing: true)
                self = mixed.isBetter(than: self) ? mixed : self
            }
            if !isTight {
                return
            }
        }
        self = starts.reduce(into: Self?.none) { best, start in
            let layout = Self.largest(bubbles, groups, from: start, in: area, atLeast: best?.scale)
            if layout.isBetter(than: best) {
                best = layout
            }
        } ?? self
        guard places.count == bubbles.count, places.contains(where: { $0 != nil }) else {
            return
        }
        let start = BubbleSlots.filled(places, with: starts[0])
        let exchanged = BubbleSlots.exchanged(start, groups: groups.map(\.bubbles), in: size)
        // They only push each other away. If that is not enough, they pass each other, and in the end some change places.
        for (start, growing) in [(start, false), (start, true), (exchanged, true)] {
            let current = Self.largest(bubbles, groups, from: start, growing: growing, in: area)
            if current.isNearly(as: self) {
                self = current
                return
            }
        }
    }

    /// Whether discs overlap that should not.
    var isTight: Bool {
        strain >= Self.tolerance
    }

    /// Whether nothing has changed that could need another arrangement.
    func isMade(for bubbles: [Bubble], in size: CGSize, beside obstacles: [CGRect]) -> Bool {
        self.bubbles == bubbles && area == DiscSolver.Area(size: size, obstacles: obstacles)
    }

    /// The same apps with one bubble somewhere else. The others start where they were, and make room.
    /// - Parameters:
    ///   - index: The bubble that somebody moves. It stays exactly at its new place.
    ///   - places: Where the homes were before.
    func moving(_ index: Int, to place: CGPoint, from places: [CGPoint]) -> Self {
        var starts = places
        let place = area.nearest(to: place, radius: homes[index].radius + scale.margin)
        starts[index] = place
        func arranged(_ held: DiscSolver.Held, mayCross: Bool) -> Self {
            Self(bubbles, groups, from: starts, isFree: true, held: held, mayCross: mayCross, scale: scale, in: area)
        }
        // Nobody makes room if the way to shared apps has to go across another bubble anyway.
        for (held, mayCross) in [(DiscSolver.Held.all, false), (.one(index), false), (.all, true)] {
            let layout = arranged(held, mayCross: mayCross)
            if !layout.isTight {
                return layout
            }
        }
        let pushed = arranged(.one(index), mayCross: true)
        // If the one in the way has no room behind it, it goes to where the other one has come from.
        let others = homes.indices.filter { $0 != index }
        guard pushed.strain > Self.crowding,
              let closest = others.min(by: { depth(of: $0, places, at: place) > depth(of: $1, places, at: place) }) else {
            return pushed
        }
        starts[closest] = places[index]
        let exchanged = arranged(.one(index), mayCross: true)
        return exchanged.strain < pushed.strain / 2 ? exchanged : pushed
    }

    /// How deep a point is in a home.
    private func depth(of index: Int, _ places: [CGPoint], at point: CGPoint) -> Double {
        homes[index].radius - places[index].distance(to: point)
    }

    /// The final arrangement after somebody has let go of a bubble.
    /// - Parameter index: The bubble that should stay where it is.
    func settled(_ index: Int) -> Self {
        let places = homes.map(\.center)
        func arranged(_ scale: Scale, _ held: DiscSolver.Held, growing: Bool = false, mayCross: Bool) -> Self {
            Self(bubbles, groups, from: places, growing: growing, isFree: true, held: held, mayCross: mayCross, scale: scale, in: area)
        }
        /// Whether bubbles only move because they need more room now.
        func isClose(_ layout: Self) -> Bool {
            zip(layout.homes, homes).allSatisfy { new, old in
                new.center.distance(to: old.center) < Self.shortWay + 2 * (new.radius - old.radius)
            }
        }
        // Icons grow again as soon as there is enough room. Their names are worth any way.
        for larger in Scale.all.prefix(while: { $0 != scale }) {
            let bringsNames = larger.showsNames != scale.showsNames
            for mayCross in bringsNames ? [false, true] : [false] {
                let layout = arranged(larger, .one(index), mayCross: mayCross)
                if !layout.isTight, bringsNames || isClose(layout) {
                    return layout.confirmed()
                }
            }
        }
        // If it is too tight, the bubble gives way a bit, or all icons get smaller. Names should stay.
        let scales = scale.andSmaller()
        for (scales, mayCross) in [(scale.andSmaller(downTo: Self.sizeForConnections), false), (scales, true)] {
            if !isTight, mayCross || crossing < Self.tolerance {
                return confirmed()
            }
            for smaller in scales {
                let held = arranged(smaller, .one(index), mayCross: mayCross)
                if !held.isTight {
                    return held.confirmed()
                }
                let relaxed = arranged(smaller, .none, mayCross: mayCross)
                if !relaxed.isTight, relaxed.homes[index].center.distance(to: places[index]) < Self.longestWay {
                    return relaxed.confirmed()
                }
            }
        }
        // The others pass each other, and in the end this one too.
        for held in [DiscSolver.Held.one(index), .none] {
            for smaller in scales {
                let mixed = arranged(smaller, held, growing: true, mayCross: true)
                if !mixed.isTight {
                    return mixed.confirmed()
                }
            }
        }
        return confirmed()
    }

    /// What somebody sees who opens the page the next time, so that nothing has moved until then.
    private func confirmed() -> Self {
        var layout = self
        for round in 1...8 {
            // Rarely, bubbles never come to rest. Slightly smaller apps give them more room.
            let smaller = round.isMultiple(of: 4) ? layout.scale.andSmaller().first { $0.appSize < layout.scale.appSize } : nil
            let next = Self(
                bubbles, in: area.size, beside: area.obstacles, near: layout.homes.map(\.center), appSize: (smaller ?? layout.scale).appSize
            )
            defer { layout = next }
            if next.homes == layout.homes {
                break
            }
        }
        return layout
    }

    /// Only a clearly better arrangement is worth it that bubbles leave their places.
    private func isNearly(as best: Self) -> Bool {
        !isTight && scale.icon >= best.scale.icon * 0.72 && (scale.showsNames || !best.scale.showsNames) &&
            distanceToShared <= max(best.distanceToShared * 1.5, 24)
    }

    private func isBetter(than other: Self?) -> Bool {
        guard let other else {
            return true
        }
        if isTight || other.isTight {
            return strain < other.strain
        }
        // Between equally large icons, the one counts whose shared apps are closer.
        return scale == other.scale ? distanceToShared < other.distanceToShared - 12 : scale.isLarger(than: other.scale)
    }

    /// - Parameters:
    ///   - smallest: Nobody needs an arrangement with smaller icons than this.
    ///   - appSize: Nobody wants larger ones than this.
    private static func largest(
        _ bubbles: [Bubble],
        _ groups: [Group],
        from starts: [CGPoint?],
        growing: Bool = true,
        isFree: Bool = false,
        in area: DiscSolver.Area,
        atLeast smallest: Scale? = nil,
        upTo appSize: Double = .infinity
    ) -> Self {
        // Nobody has to move as long as there is a gap for all shared apps.
        let held = isFree && !growing ? [DiscSolver.Held.all, .none] : [.none]
        var last = Self()
        func fitting(_ scale: Scale, mayCross: Bool) -> Self? {
            for held in held {
                last = Self(
                    bubbles, groups, from: starts, growing: growing, isFree: isFree, held: held, mayCross: mayCross, scale: scale, in: area
                )
                // Nobody goes far away only for the way to shared apps.
                let isNear = zip(starts, last.homes).allSatisfy { ($0 ?? $1.center).distance(to: $1.center) < longestWay }
                if !last.isTight, mayCross || !isFree || isNear {
                    return last
                }
            }
            return nil
        }
        for scale in Scale.all where scale.appSize < appSize * sizeTolerance || scale == Scale.all.last {
            if let layout = fitting(scale, mayCross: false) {
                return layout
            }
            if isFree, let layout = fitting(scale, mayCross: true) {
                for smaller in scale.andSmaller(downTo: sizeForConnections).dropFirst() {
                    if let better = fitting(smaller, mayCross: false) {
                        return better
                    }
                }
                return layout
            }
            if scale == smallest {
                break
            }
        }
        return last
    }

    private init() {}

    private init(
        _ bubbles: [Bubble],
        _ groups: [Group],
        from starts: [CGPoint?],
        growing: Bool = false,
        isFree: Bool,
        held: DiscSolver.Held = .none,
        mayCross: Bool = false,
        scale: Scale,
        in area: DiscSolver.Area
    ) {
        self.bubbles = bubbles
        self.area = area
        self.scale = scale
        self.groups = groups
        let shared = Set(groups.flatMap(\.apps))
        let own = bubbles.map { $0.apps.filter { !shared.contains($0) } }
        let homeRows = zip(bubbles, own).map { bubble, own in
            DiscRows(
                cells: own.count + (bubble.hasAddButton ? 1 : 0),
                cell: scale.cell,
                title: bubble.fullTitle(at: scale),
                padding: scale.padding
            )
        }
        let groupRows = groups.map { DiscRows(cells: $0.apps.count, cell: scale.cell, title: .zero, padding: scale.padding * 0.7) }

        var solver = DiscSolver(area: area, scale: scale, isFree: isFree, held: held, mayCross: mayCross)
        guard scale == Scale.all.last || solver.canHold((homeRows + groupRows).map(\.radius)) else {
            strain = .infinity
            return
        }
        solver.addHomes(radii: homeRows.map(\.radius), at: starts)
        for (index, rows) in groupRows.enumerated() {
            solver.addGroup(radius: rows.radius, of: groups[index].bubbles, order: index)
        }
        solver.solve(growing: growing)
        strain = solver.strain
        distanceToShared = solver.distanceToShared
        crossing = solver.crossing

        homes = zip(solver.centers, homeRows).map { Disc(center: $0, radius: $1.radius) }
        for (index, rows) in homeRows.enumerated() {
            let center = homes[index].center
            titles.append(center.moved(y: rows.titleY))
            place(own[index], rows.places, around: center)
            addButtons.append(bubbles[index].hasAddButton ? rows.places.last.map { center.moved(x: $0.x, y: $0.y) } : nil)
        }
        for (index, rows) in groupRows.enumerated() {
            let center = solver.centers[homes.count + index]
            self.groups[index].disc = Disc(center: center, radius: rows.radius)
            place(groups[index].apps, rows.places, around: center)
        }
    }

    private mutating func place(_ numbers: [Int], _ places: [CGPoint], around center: CGPoint) {
        for (app, place) in zip(numbers, places) {
            apps[app] = center.moved(x: place.x, y: place.y)
        }
    }

    private static func groups(of bubbles: [Bubble]) -> [Group] {
        var bubblesOfApp: [Int: [Int]] = [:]
        for (index, bubble) in bubbles.enumerated() {
            for app in bubble.apps {
                bubblesOfApp[app, default: []].append(index)
            }
        }
        var groups: [Group] = []
        for (app, bubbles) in bubblesOfApp.sorted(by: { $0.key < $1.key }) where bubbles.count > 1 {
            if let index = groups.firstIndex(where: { $0.bubbles == bubbles }) {
                groups[index].apps.append(app)
            } else {
                groups.append(Group(bubbles: bubbles, apps: [app]))
            }
        }
        return groups
    }
}

extension BubbleLayout.Bubble {
    /// The name with its note, if there is space for one, and a bit of space above the apps.
    func fullTitle(at scale: BubbleLayout.Scale) -> CGSize {
        scale.showsNotes && note.height > 0
            ? CGSize(width: max(title.width, note.width), height: title.height + note.height)
            : title
    }
}

private extension BubbleLayout.Scale {
    func isLarger(than other: Self) -> Bool {
        let order = Self.all
        return order.firstIndex(of: self) ?? order.count < order.firstIndex(of: other) ?? order.count
    }
}

extension CGPoint {
    func moved(x: Double = 0, y: Double = 0) -> CGPoint {
        CGPoint(x: self.x + x, y: self.y + y)
    }

    func distance(to other: CGPoint) -> Double {
        let x = other.x - self.x, y = other.y - self.y
        return (x * x + y * y).squareRoot()
    }
}
