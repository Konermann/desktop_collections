import AppKit

struct BubbleFixture: Decodable {
    struct Bubble: Decodable {
        var title: [Double]
        var note: [Double]?
        var apps: [Int]
        var hasAddButton: Bool?
    }

    struct Expected: Decodable {
        var icon: Double
        var showsNames: Bool
        var homes: [[Double]]
        var shared: [[Double]]
    }

    struct LayoutCase: Decodable {
        var name: String
        var size: [Double]
        var obstacles: [[Double]]
        var places: [[Double]?]?
        /// How large apps were when somebody has chosen these places.
        var appSize: Double?
        var bubbles: [Bubble]
        var expected: Expected?
        /// The bubble that somebody moves to a point.
        var moved: Int?
        var to: [Double]?
        var whileHeld: Expected?
        var afterwards: Expected?
        /// The arrow keys that move it.
        var keys: [String]?

        func layout() -> BubbleLayout {
            func size(_ sides: [Double]?) -> CGSize {
                sides.map { CGSize(width: $0[0], height: $0[1]) } ?? .zero
            }
            return BubbleLayout(
                bubbles.map {
                    .init(title: size($0.title), note: size($0.note), apps: $0.apps, hasAddButton: $0.hasAddButton ?? true)
                },
                in: size(self.size),
                beside: obstacles.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) },
                near: (places ?? []).map { $0.map { CGPoint(x: $0[0], y: $0[1]) } },
                appSize: appSize
            )
        }
    }

    struct DropCase: Decodable {
        var name: String
        var from: Set<String>
        var target: Set<String>
        var keeps: Bool
        var expected: Set<String>
    }

    var layoutCases: [LayoutCase]
    var moveCases: [LayoutCase]
    var keyCases: [LayoutCase]
    var dropCases: [DropCase]
}

private func check(_ layout: BubbleLayout, _ expected: BubbleFixture.Expected?, _ name: String) throws {
    let expected = try require(expected, "\(name): there is nothing to compare with")
    try expect(
        layout.scale.icon == expected.icon && layout.scale.showsNames == expected.showsNames,
        "\(name): expected icons of \(expected.icon), got \(layout.scale.icon)"
    )
    func values(_ disc: BubbleLayout.Disc) -> [Double] {
        [disc.center.x, disc.center.y, disc.radius]
    }
    for (discs, wanted) in [(layout.homes, expected.homes), (layout.groups.map(\.disc), expected.shared)] {
        let isSame = discs.count == wanted.count && zip(discs, wanted).allSatisfy { disc, wanted in
            zip(values(disc), wanted).allSatisfy { abs($0 - $1) < 0.2 }
        }
        try expect(isSame, "\(name): expected discs at \(wanted), got \(discs.map(values))")
    }
}

func testBubblesAreArrangedLikeOnLinux() throws {
    for example in try fixture("bubble-cases.json", as: BubbleFixture.self).layoutCases {
        let layout = example.layout()
        try check(layout, example.expected, example.name)
        try checkApps(of: example, in: layout)
    }
}

func testBubblesMakeRoomLikeOnLinux() throws {
    for example in try fixture("bubble-cases.json", as: BubbleFixture.self).moveCases {
        let before = example.layout(), moved = try require(example.moved, "\(example.name): nothing moves")
        let place = try require(example.to.map { CGPoint(x: $0[0], y: $0[1]) }, "\(example.name): it has no goal")
        let held = before.moving(moved, to: place, from: before.homes.map(\.center))
        try check(held, example.whileHeld, "\(example.name), while somebody holds it")
        try check(held.settled(moved), example.afterwards, "\(example.name), afterwards")
        try checkApps(of: example, in: held.settled(moved))
    }
}

func testKeysDoTheSameAsOnLinux() throws {
    let directions: [String: SIMD2<Double>] = ["left": [-1, 0], "right": [1, 0], "up": [0, -1], "down": [0, 1]]
    for example in try fixture("bubble-cases.json", as: BubbleFixture.self).keyCases {
        let ids = example.bubbles.map { _ in BubbleID.collection(UUID()) }
        func size(_ sides: [Double]?) -> CGSize {
            sides.map { CGSize(width: $0[0], height: $0[1]) } ?? .zero
        }
        let apps = Set(example.bubbles.flatMap(\.apps)).sorted().map { number in
            let app = SettingsApp(
                entry: known("\(number)", "App"), name: "App", isRunning: false, places: [], opensWindowPerCollection: false,
                icon: { NSImage() }
            )
            return BubbleContent.App(app: app, bubbles: Set(zip(ids, example.bubbles).filter { $1.apps.contains(number) }.map(\.0)))
        }
        var scene = BubbleScene()
        scene.show(
            BubbleContent(bubbles: ids.map { .init(id: $0, name: "Bubble", color: .quickAccess) }, apps: apps),
            titles: Dictionary(uniqueKeysWithValues: zip(ids, example.bubbles.map { BubbleTitle(name: size($0.title), note: size($0.note)) })),
            in: CGRect(origin: .zero, size: size(example.size)),
            beside: example.obstacles.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) },
            at: nil
        )

        var reached: [BubbleScene.Element] = [.title(ids[0])], index = 0
        while index < reached.count {
            let next = directions.values.compactMap { BubbleKeyboard.next(from: reached[index], toward: $0, in: scene) }
            reached += Set(next).filter { !reached.contains($0) }
            index += 1
        }
        try expect(reached.count == 2 * ids.count + apps.count, "\(example.name): only \(reached.count) elements can be reached")

        let moved = ids[try require(example.moved, "\(example.name): nothing moves")]
        for key in example.keys ?? [] {
            _ = scene.nudge(moved, toward: directions[key] ?? .zero, at: nil)
        }
        try check(scene.layout, example.afterwards, example.name)
    }
}

/// Nobody should find anything somewhere else after opening the page again.
func testChosenPlacesNeverChangeByThemselves() throws {
    let example = try require(try fixture("bubble-cases.json", as: BubbleFixture.self).moveCases.first, "expected a case")
    var layout = example.layout()
    var random = 7
    func next(_ limit: Double) -> Double {
        random = (random * 1_103_515_245 + 12_345) % 2_147_483_648
        return Double(random) / 2_147_483_648 * limit
    }
    for drag in 0..<60 {
        let moved = Int(next(Double(layout.homes.count))), goal = CGPoint(x: next(example.size[0]), y: next(example.size[1]))
        layout = layout.moving(moved, to: goal, from: layout.homes.map(\.center)).settled(moved)
        try checkApps(of: example, in: layout)
        var later = example
        later.places = layout.homes.map { [$0.center.x, $0.center.y] }
        later.appSize = layout.scale.appSize
        let again = later.layout()
        try expect(
            again.homes == layout.homes && again.apps == layout.apps,
            "after drag \(drag), everything should be there again, but bubbles are at \(again.homes) instead of \(layout.homes)"
        )
    }
}

/// Every app has to be in exactly the bubbles that it belongs to, and none may hide another one.
private func checkApps(of example: BubbleFixture.LayoutCase, in layout: BubbleLayout) throws {
    let half = layout.scale.icon / 2
    for (index, bubble) in example.bubbles.enumerated() {
        let shared = layout.groups.filter { $0.bubbles.contains(index) }
        let discs = [layout.homes[index]] + shared.map(\.disc)
        for (app, place) in layout.apps {
            let depth = discs.map { $0.radius - $0.center.distance(to: place) }.max() ?? 0
            try expect(
                bubble.apps.contains(app) ? depth >= half - 0.01 : depth < -half,
                "\(example.name): app \(app) is at \(place), which is \(depth) deep in bubble \(index)"
            )
        }
    }
    let places = Array(layout.apps.values) + layout.addButtons.compactMap { $0 }
    for (index, place) in places.enumerated() {
        let nearest = places[..<index].map { $0.distance(to: place) }.min() ?? .infinity
        try expect(nearest > layout.scale.icon, "\(example.name): two icons are only \(nearest) apart")
    }
}

func testBubblesStayWhereTheyAre() throws {
    let cases = try fixture("bubble-cases.json", as: BubbleFixture.self).layoutCases
    let before = cases[0].layout()
    // The second collection gets an app of the first one.
    var example = cases[0]
    example.bubbles[1].apps.append(1)
    example.places = before.homes.map { [$0.center.x, $0.center.y] }
    let after = example.layout()
    for (old, new) in zip(before.homes, after.homes) {
        let way = old.center.distance(to: new.center)
        try expect(way < 70, "a bubble should not cross the page because of one app, but it moved by \(way)")
    }
    try checkApps(of: example, in: after)
}

func testDropsFollowTheSharedRules() throws {
    let work = UUID(), study = UUID()
    let ids: [String: BubbleID] = [
        "work": .collection(work), "study": .collection(study),
        "quick access": .quickAccess, "only in search": .searchOnly, "hidden": .hidden
    ]
    for example in try fixture("bubble-cases.json", as: BubbleFixture.self).dropCases {
        func bubbles(_ names: Set<String>) throws -> Set<BubbleID> {
            Set(try names.map { try require(ids[$0], "\(example.name): unknown bubble \($0)") })
        }
        let places = BubbleDrop.places(
            from: Set(try bubbles(example.from).compactMap(\.place)),
            on: try bubbles(example.target),
            keeps: example.keeps
        )
        let expected = Set(try bubbles(example.expected).compactMap(\.place))
        try expect(places == expected, "\(example.name): expected \(example.expected), got \(places)")
    }
}

func testBubblesMoveSmoothly() throws {
    try expect(Smootherstep.value(-1) == 0 && Smootherstep.value(0.5) == 0.5 && Smootherstep.value(2) == 1, "it goes from 0 to 1")
    let part = BubblePart.app("notes")
    func pose(_ x: Double) -> BubblePose {
        BubblePose(center: CGPoint(x: x, y: 0), size: 10)
    }
    func go(_ motion: inout BubbleMotion, to x: Double, at time: Double?) {
        let start = time.map { time in motion.pose(of: part, at: time).map { [part: $0] } ?? [:] }
        motion.move(to: [part: pose(x)], at: time ?? 0, from: start) { _, pose, _ in pose } exit: { $1.gone }
    }
    var motion = BubbleMotion()
    go(&motion, to: 100, at: nil)
    try expect(motion.pose(of: part, at: 0)?.center.x == 100 && !motion.isMoving(at: 0), "without a time, it is there at once")

    go(&motion, to: 200, at: 10)
    var last = 100.0
    for step in 0...20 {
        let x = try require(motion.pose(of: part, at: 10 + BubbleMotion.duration * Double(step) / 20), "expected the app").center.x
        try expect(x >= last && x <= 200, "the app should go straight to its new place, but it went from \(last) to \(x)")
        last = x
    }
    try expect(last == 200, "the app should arrive")

    // Something else happens when it is halfway there.
    go(&motion, to: 300, at: 20)
    let halfway = 20 + BubbleMotion.duration / 2
    go(&motion, to: 0, at: halfway)
    let x = try require(motion.pose(of: part, at: halfway), "expected the app").center.x
    try expect(abs(x - 250) < 0.01, "a new way should start where the app is, not at \(x)")
}

func testBranchesStayUntilTheyAreGone() throws {
    let branch = BubblePart.branch(.quickAccess, group: 7)
    let pose = BubblePose(center: .zero, size: 40)
    var motion = BubbleMotion()
    func show(_ parts: [BubblePart: BubblePose], at time: Double) {
        motion.move(to: parts, at: time, from: motion.ends) { _, pose, _ in pose } exit: { $1.gone }
    }
    show([branch: pose, .home(.quickAccess): pose], at: 0)
    try expect(motion.branches == [.quickAccess: [7]], "the bubble should reach out to its shared app")
    show([.home(.quickAccess): pose], at: 1)
    try expect(motion.branches == [.quickAccess: [7]], "a branch on its way out should still be drawn")
    show([.home(.quickAccess): pose], at: 2)
    try expect(motion.branches.isEmpty, "a branch that nobody sees should be gone")
}

func testCloudsGoAroundTheirDiscs() throws {
    var cloud = BubbleCloud()
    let home = BubbleLayout.Disc(center: CGPoint(x: 100, y: 100), radius: 50)
    let shared = BubbleLayout.Disc(center: CGPoint(x: 260, y: 100), radius: 30)
    cloud.add(home, waves: CloudWaves(seed: 1, time: 2))
    cloud.add(shared, waves: CloudWaves(seed: 2, time: 2))
    cloud.connect(home, shared)
    for point in [home.center, shared.center, CGPoint(x: 190, y: 100)] {
        try expect(cloud.depth(at: point) > 0, "\(point) should be inside")
    }
    for point in [CGPoint(x: 100, y: 180), CGPoint(x: 190, y: 160), CGPoint(x: 320, y: 100)] {
        try expect(cloud.depth(at: point) < 0, "\(point) should be outside")
    }
    // What the graphics card draws has to end where the pointer thinks that it ends. Some machines for tests have none.
    guard let renderer = CloudRenderer.shared else {
        return
    }
    cloud.color = BubbleColor(hex: 0xff0000)
    let picture = try require(renderer.picture(of: [cloud], .init(), size: CGSize(width: 330, height: 200), scale: 1), "expected a picture")
    let bytes = try require(picture.dataProvider?.data as Data?, "expected its pixels")
    for x in stride(from: 5, to: 330, by: 9) {
        for y in stride(from: 5, to: 200, by: 9) {
            let depth = cloud.depth(at: CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5))
            let red = bytes[y * picture.bytesPerRow + x * 4 + 2], alpha = bytes[y * picture.bytesPerRow + x * 4 + 3]
            if depth > 3 {
                try expect(red > 30 && alpha > 30, "\(x), \(y) is \(depth) inside, but its color is only \(red) of \(alpha)")
            } else if depth < -29 {
                try expect(alpha == 0, "\(x), \(y) is \(-depth) outside, but not empty")
            }
        }
    }
}
