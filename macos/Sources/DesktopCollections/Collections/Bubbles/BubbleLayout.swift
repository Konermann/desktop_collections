import Foundation

/// Arranges bubbles so that every app is inside exactly the bubbles it belongs to.
///
/// Each bubble has a home: a disc with its name, the apps that only it has, and the button that adds more. Apps that
/// several bubbles share get a disc of their own, which touches all of these homes. The outline of a bubble goes
/// around its home and all discs that it shares.
///
/// Both apps arrange them in the same way, which `shared/fixtures/bubble-cases.json` makes sure of.
struct BubbleLayout {
    struct Bubble {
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

        /// How deep shared apps reach into the homes that they touch, without covering an app there.
        var sink: Double {
            min(padding, 12)
        }

        var showsNotes: Bool {
            icon >= 30
        }

        var cell: CGSize {
            showsNames
                ? CGSize(width: max(icon * 1.5, 58), height: icon + 21)
                : CGSize(width: icon * 1.24, height: icon * 1.24)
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

    /// - Parameters:
    ///   - obstacles: Parts of the area that are not free.
    ///   - places: Where the homes are now. They stay close to it if everything still fits there.
    init(_ bubbles: [Bubble], in size: CGSize, beside obstacles: [CGRect] = [], near places: [CGPoint?] = []) {
        let groups = Self.groups(of: bubbles)
        let area = DiscSolver.Area(size: size, obstacles: obstacles)
        let starts = BubbleSlots.starts(count: bubbles.count, groups: groups.map(\.bubbles), in: size)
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

    /// Only a clearly better arrangement is worth it that bubbles leave their places.
    private func isNearly(as best: Self) -> Bool {
        strain < Self.tolerance && scale.icon >= best.scale.icon * 0.72 && (scale.showsNames || !best.scale.showsNames) &&
            distanceToShared <= max(best.distanceToShared * 1.5, 24)
    }

    private func isBetter(than other: Self?) -> Bool {
        guard let other else {
            return true
        }
        if strain >= Self.tolerance || other.strain >= Self.tolerance {
            return strain < other.strain
        }
        // Between equally large icons, the one counts whose shared apps are closer.
        return scale == other.scale ? distanceToShared < other.distanceToShared - 12 : scale.isLarger(than: other.scale)
    }

    /// - Parameter smallest: Nobody needs an arrangement with smaller icons than this.
    private static func largest(
        _ bubbles: [Bubble],
        _ groups: [Group],
        from starts: [CGPoint],
        growing: Bool = true,
        in area: DiscSolver.Area,
        atLeast smallest: Scale? = nil
    ) -> Self {
        var layout: Self?
        for scale in Scale.all {
            if let layout, layout.strain < tolerance || layout.scale == smallest {
                break
            }
            layout = Self(bubbles, groups, from: starts, growing: growing, scale: scale, in: area)
        }
        return layout ?? Self()
    }

    private init() {}

    private init(
        _ bubbles: [Bubble], _ groups: [Group], from starts: [CGPoint], growing: Bool, scale: Scale, in area: DiscSolver.Area
    ) {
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

        var solver = DiscSolver(area: area, scale: scale)
        guard scale == Scale.all.last || solver.canHold((homeRows + groupRows).map(\.radius)) else {
            strain = .infinity
            return
        }
        for (index, rows) in homeRows.enumerated() {
            solver.addHome(radius: rows.radius, at: starts[index], bubble: index)
        }
        for (index, rows) in groupRows.enumerated() {
            solver.addGroup(radius: rows.radius, of: groups[index].bubbles, order: index)
        }
        solver.solve(growing: growing)
        strain = solver.strain
        distanceToShared = solver.distanceToShared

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
