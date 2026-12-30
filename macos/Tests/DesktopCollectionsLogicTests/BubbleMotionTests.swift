import AppKit

private struct MotionFixture: Decodable {
    struct Disc: Decodable {
        var rest: [Double]
        var radius: Double
        var homes: [Int]?
    }

    struct Start: Decodable {
        var disc: Int
        var push: [Double]?
        var way: [Double]?
    }

    struct Pointer: Decodable {
        var from: [Double]
        var to: [Double]
        var pictures: Int
        var holds: Int?
    }

    struct Moment: Decodable {
        var picture: Int
        var ways: [[Double]]
        var delays: [[Double]]
        var stretches: [[Double]]
        var unrest: [Double]
    }

    struct Case: Decodable {
        var name: String
        var area: [Double]
        var gap: Double
        var margin: Double
        var discs: [Disc]
        var start: [Start]?
        var pointer: Pointer?
        var picturesPerSecond: Double
        /// What the user has chosen, if it is not the standard.
        var time: Double?
        var strength: Double?
        var expected: [Moment]
    }

    var motionCases: [Case]
}

/// Moves the discs of an example from one picture to the next.
private struct MovingDiscs {
    let example: MotionFixture.Case
    let bodies: [BubblePhysics.Body]
    var physics = BubblePhysics()
    private var picture = 0
    private var lastPlace: CGPoint?

    init(_ example: MotionFixture.Case) {
        self.example = example
        physics.feel = MotionFeel(time: example.time ?? physics.feel.time, strength: example.strength ?? 1)
        bodies = example.discs.enumerated().map { index, disc in
            .init(disc: .shared(index), rest: CGPoint(x: disc.rest[0], y: disc.rest[1]), radius: disc.radius, homes: disc.homes ?? [])
        }
        for start in example.start ?? [] {
            let body = bodies[start.disc]
            if let way = start.way {
                physics.move(body.disc, restsAt: body.rest, instead: body.rest.moved(x: way[0], y: way[1]))
            }
            if let push = start.push {
                physics.push(body.disc, by: SIMD2(push[0], push[1]))
            }
        }
    }

    mutating func goOn() {
        picture += 1
        let area = CGRect(x: example.area[0], y: example.area[1], width: example.area[2], height: example.area[3])
        let room = BubblePhysics.Room(area: area, gap: example.gap, margin: example.margin)
        physics.step(bodies, in: room, nextPointer(), by: 1 / example.picturesPerSecond)
    }

    private mutating func nextPointer() -> BubblePhysics.Pointer? {
        guard let pointer = example.pointer, picture <= pointer.pictures else {
            return nil
        }
        let start = CGPoint(x: pointer.from[0], y: pointer.from[1]), share = Double(picture) / Double(pointer.pictures)
        let way = SIMD2(pointer.to[0] - start.x, pointer.to[1] - start.y) * share
        let place = start.moved(x: way.x, y: way.y)
        defer { lastPlace = place }
        return .init(
            place: place, way: SIMD2(place) - SIMD2(lastPlace ?? start),
            held: pointer.holds.map { (bodies[$0].disc, bodies[$0].rest.moved(x: way.x, y: way.y)) }
        )
    }
}

func testBubblesMoveLikeOnLinux() throws {
    for example in try fixture("bubble-cases.json", as: MotionFixture.self).motionCases {
        var discs = MovingDiscs(example)
        for picture in 1...(example.expected.last?.picture ?? 1) {
            discs.goOn()
            guard let moment = example.expected.first(where: { $0.picture == picture }) else {
                continue
            }
            for (index, body) in discs.bodies.enumerated() {
                let motion = discs.physics[body.disc]
                func check(_ value: SIMD2<Double>, _ expected: [Double], _ name: String, by tolerance: Double) throws {
                    try expect(
                        (value - SIMD2(expected[0], expected[1])).length < tolerance,
                        "\(example.name), picture \(picture): expected \(name) of disc \(index) to be \(expected), got \(value)"
                    )
                }
                try check(motion.way, moment.ways[index], "the way", by: 0.05)
                try check(motion.delay.value, moment.delays[index], "the delay", by: 0.05)
                try check(motion.stretch.value, moment.stretches[index], "the stretch", by: 0.003)
                try expect(abs(motion.unrest - moment.unrest[index]) < 0.003, "\(example.name): the outline should vibrate as much")
            }
        }
    }
}

// MARK: The whole page

private let work = BubbleID.collection(UUID()), study = BubbleID.collection(UUID())

/// The bubbles as a display with 120 pictures per second shows them.
private struct Film {
    var scene = BubbleScene()
    var time = 10.0
    let area = CGRect(x: 10, y: 0, width: 812, height: 440)

    private static func app(_ name: String, in bubbles: Set<BubbleID>) -> BubbleContent.App {
        let settingsApp = SettingsApp(
            entry: known(name, name), name: name, isRunning: false, places: [], opensWindowPerCollection: false, icon: { NSImage() }
        )
        return .init(app: settingsApp, bubbles: bubbles)
    }

    static func content(editorIn editor: Set<BubbleID> = [work]) -> BubbleContent {
        BubbleContent(
            bubbles: [work, study, .quickAccess, .searchOnly].map { .init(id: $0, name: "Bubble", color: .quickAccess) },
            apps: [
                app("Editor", in: editor), app("Mail", in: [work, study]), app("Reader", in: [study]),
                app("Notes", in: [.quickAccess]), app("Player", in: [.searchOnly])
            ].filter { !$0.bubbles.isEmpty }
        )
    }

    /// Four collections, and three apps in every bubble.
    static let fullContent: BubbleContent = {
        let bubbles = (0..<4).map { _ in BubbleID.collection(UUID()) } + [.quickAccess, .searchOnly]
        return BubbleContent(
            bubbles: bubbles.map { .init(id: $0, name: "Bubble", color: .quickAccess) },
            apps: (0..<18).map { app("App \($0)", in: [bubbles[$0 / 3]]) }
        )
    }()

    init(_ content: BubbleContent = Self.content(), places: ChosenPlaces = .init()) {
        show(content, places: places, at: nil)
    }

    mutating func show(_ content: BubbleContent, places: ChosenPlaces = .init(), at time: Double?) {
        let titles = Dictionary(uniqueKeysWithValues: content.bubbles.map { ($0.id, BubbleTitle(name: CGSize(width: 70, height: 25))) })
        scene.show(content, titles: titles, in: area, places: places, at: time)
    }

    func rest(_ id: BubbleID) throws -> CGPoint {
        try require(scene.pose(of: .home(id), at: nil), "expected \(id)").center
    }

    /// Nothing may ever jump.
    mutating func play(_ seconds: Double, _ change: (inout Self, Double) -> Void = { _, _ in }) throws {
        let count = Int((seconds * 120).rounded())
        for picture in 1...count {
            let before = places()
            time += 1 / 120
            change(&self, Double(picture) / Double(count))
            scene.advance(to: time, by: 1 / 120, pointer: nil)
            for (part, place) in places() {
                let way = before[part].map { $0.distance(to: place) } ?? 0
                try expect(way < 45, "\(part) jumped by \(way)")
            }
        }
    }

    private func places() -> [BubblePart: CGPoint] {
        let parts = scene.content.bubbles.flatMap { [BubblePart.home($0.id), .title($0.id)] } + scene.content.apps.map { .app($0.id) }
        return Dictionary(uniqueKeysWithValues: parts.compactMap { part in scene.pose(of: part, at: time).map { (part, $0.center) } })
    }

    /// - Parameter pause: Without it, the bubble still has its speed when somebody lets go of it.
    mutating func carry(_ id: BubbleID, by way: CGSize, in seconds: Double, pause: Double = 0) throws {
        try play(seconds) { film, share in
            film.scene.carry(.title(id), by: CGSize(width: way.width * share, height: way.height * share), at: film.time)
        }
        if pause > 0 {
            try play(pause)
        }
    }
}

func testCarriedBubblesStayWhereTheyAreDropped() throws {
    var film = Film()
    let start = try film.rest(work), other = try film.rest(study)
    try film.carry(work, by: CGSize(width: other.x - start.x, height: other.y - start.y), in: 0.5, pause: 0.6)
    let held = try require(film.scene.pose(of: .home(work), at: film.time), "expected the bubble").center
    try expect(held.distance(to: other) < 2, "the bubble should be at the pointer, but it is \(held.distance(to: other)) away")
    try expect(try film.rest(study).distance(to: other) > 100, "the other one should have made room")

    let places = film.scene.drop(at: film.time)
    try film.play(4)
    try expect(!film.scene.isMoving(at: film.time), "everything should come to rest")
    for bubble in film.scene.content.bubbles {
        let rest = try film.rest(bubble.id)
        let visible = try require(film.scene.pose(of: .home(bubble.id), at: film.time), "expected the bubble").center
        try expect(visible.distance(to: rest) < 0.1, "a bubble should be where it belongs")
        let place = try require(places.middles[bubble.id], "every bubble should tell its place")
        let same = CGPoint(x: film.area.minX + place.x * film.area.width, y: film.area.minY + place.y * film.area.height)
        try expect(same.distance(to: rest) < 0.01, "expected a bubble at \(rest), but it says \(same)")
    }
    try expect(try film.rest(work).distance(to: other) < 3, "the bubble should stay where it has been dropped")

    let later = Film(places: places)
    for bubble in later.scene.content.bubbles {
        let way = try later.rest(bubble.id).distance(to: film.rest(bubble.id))
        try expect(way < 0.01, "the next time, every bubble should be there again, but one is \(way) away")
    }
    try expect(later.scene.layout.scale == film.scene.layout.scale, "apps should be as large as before")
}

/// Bubbles that only push each other away can never swap.
func testSwappedBubblesComeToRest() throws {
    let bubbles = Film.fullContent.bubbles.map(\.id)
    for (first, second) in [(0, 2), (2, 0), (1, 4), (3, 5), (5, 0)] {
        for isCancelled in [false, true] {
            var film = Film(Film.fullContent)
            let start = try film.rest(bubbles[first]), other = try film.rest(bubbles[second])
            try film.carry(bubbles[first], by: CGSize(width: other.x - start.x, height: other.y - start.y), in: 0.4, pause: 0.3)
            if isCancelled {
                film.scene.putBack(at: film.time)
            } else {
                _ = film.scene.drop(at: film.time)
            }
            try film.play(3.5)
            try expect(!film.scene.isMoving(at: film.time), "\(first) and \(second) should come to rest, cancelled: \(isCancelled)")
        }
    }
}

func testBubblesOnlyMoveForAReason() throws {
    var film = Film(Film.fullContent)
    func rests() throws -> [CGPoint] {
        try Film.fullContent.bubbles.map { try film.rest($0.id) }
    }
    let before = try rests()
    // The displays show another collection.
    var next = Film.fullContent
    next.bubbles[1].isVisible = true
    film.show(next, at: film.time)
    try expect(try rests() == before, "nothing has changed that needs another arrangement")
    // Somebody moves one, and takes that back.
    try film.carry(next.bubbles[0].id, by: CGSize(width: 260, height: 120), in: 0.3)
    _ = film.scene.drop(at: film.time)
    try expect(try rests() != before, "the bubble should have a new place")
    film.show(next, at: film.time)
    try expect(try rests() == before, "all of them should be back")
}

func testThrownBubblesGoOnABit() throws {
    var film = Film()
    let start = try film.rest(.searchOnly)
    let toLeft = start.x > film.area.midX ? -1.0 : 1
    try film.carry(.searchOnly, by: CGSize(width: 150 * toLeft, height: 0), in: 0.12)
    _ = film.scene.drop(at: film.time)
    try film.play(3)
    let way = (try film.rest(.searchOnly).x - start.x) * toLeft
    try expect(way > 250 && way < 420, "a bubble with speed should go on, but it came to rest after \(way)")
}

func testACancelledDragPutsEverythingBack() throws {
    var film = Film()
    let before = try film.scene.content.bubbles.map { try film.rest($0.id) }
    try film.carry(study, by: CGSize(width: -200, height: 60), in: 0.3)
    film.scene.putBack(at: film.time)
    try film.play(3)
    for (bubble, place) in zip(film.scene.content.bubbles, before) {
        try expect(try film.rest(bubble.id).distance(to: place) < 6, "a bubble should be back")
        try expect(film.scene.pose(of: .home(bubble.id), at: film.time) == film.scene.pose(of: .home(bubble.id), at: nil), "and rest there")
    }

    // Without motion, only the bubble itself follows the pointer.
    let start = try film.rest(work), other = try film.rest(.quickAccess)
    film.scene.carry(.bubble(work), by: CGSize(width: 90, height: 30), at: nil)
    try expect(film.scene.pose(of: .home(work), at: film.time)?.center == start.moved(x: 90, y: 30), "it should follow exactly")
    try expect(film.scene.pose(of: .home(.quickAccess), at: film.time)?.center == other, "the others should wait")
    _ = film.scene.drop(at: nil)
    try expect(!film.scene.isMoving(at: film.time), "afterwards, everything is at its place at once")
}

func testABubbleFeelsTheAppThatItGets() throws {
    var film = Film()
    try film.play(0.1)
    film.scene.carry(.app("Editor"), by: CGSize(width: 60, height: 40), at: film.time)
    let carried = try require(film.scene.pose(of: .app("Editor"), at: film.time), "expected the app").center
    film.show(Film.content(editorIn: [.quickAccess]), at: film.time)
    let dropped = try require(film.scene.pose(of: .app("Editor"), at: film.time), "expected the app").center
    try expect(dropped.distance(to: carried) < 0.01, "the app should start where it has been dropped")

    // Without a push, a bubble only goes straight from its old place to the new one.
    let start = try require(film.scene.pose(of: .home(.quickAccess), at: film.time), "expected the bubble").center
    let way = SIMD2(try film.rest(.quickAccess)) - SIMD2(start)
    let push = SIMD2(start) - SIMD2(dropped)
    var farthest = 0.0
    try film.play(0.3) { film, _ in
        let center = film.scene.pose(of: .home(.quickAccess), at: film.time)?.center ?? start
        let gone = SIMD2(center) - SIMD2(start)
        let straight = way * min(max((gone * way).sum() / max((way * way).sum(), 0.01), 0), 1)
        farthest = max(farthest, ((gone - straight) * push / push.length).sum())
    }
    try expect(farthest > 2, "the bubble should swing in the direction of the app, but only went \(farthest) further")
    try film.play(4)
    try expect(!film.scene.isMoving(at: film.time), "and come to rest")
}

func testNothingStaysBehindAfterAQuickDrag() throws {
    var film = Film()
    film.show(Film.content(editorIn: []), at: film.time)
    try film.carry(study, by: CGSize(width: 40, height: 0), in: 0.1)
    try expect(film.scene.pose(of: .app("Editor"), at: film.time)?.opacity ?? 0 > 0, "the app should still be on its way out")
    _ = film.scene.drop(at: film.time)
    try film.play(2)
    try expect(film.scene.pose(of: .app("Editor"), at: film.time)?.opacity ?? 0 == 0, "it should not stay")
}
