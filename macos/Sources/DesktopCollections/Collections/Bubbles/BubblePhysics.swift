import Foundation

/// A disc that moves as a whole.
enum BubbleDisc: Hashable {
    /// The name, the own apps and the button of a bubble.
    case home(BubbleID)
    /// Apps that several bubbles share.
    case shared(Int)
}

/// Makes the discs of the bubbles soft. They push others aside, pull those that share apps with them, and follow the
/// pointer. All springs are critically damped, so that nothing swings back and forth.
///
/// It only knows how far a disc is away from the place where it rests. When everything has calmed down, the page looks
/// exactly as `BubbleLayout` wants it. Both apps calculate the same, see `shared/fixtures/bubble-cases.json`.
struct BubblePhysics {
    typealias Way = SIMD2<Double>

    struct Body {
        let disc: BubbleDisc
        /// Where it rests, and how large it is.
        var rest: CGPoint
        var radius: Double
        /// The homes that a shared disc touches, as positions in the same list.
        var homes: [Int] = []
    }

    /// Where the discs are.
    struct Room {
        var area: CGRect
        /// Between bubbles that share nothing, and between a bubble and the edge.
        var gap: Double
        var margin: Double
    }

    struct Pointer {
        var place: CGPoint
        /// How far it has come since the last step.
        var way = Way.zero
        /// The disc that it holds, and where the middle of the disc should be now.
        var held: (disc: BubbleDisc, middle: CGPoint)?
    }

    /// How a disc moves at the moment.
    struct Movement {
        /// The way from the place where it rests, in points and in points per second.
        var way = Way.zero
        var speed = Way.zero
        /// What is inside is a bit late.
        var delay = Soft<Way>()
        /// How much longer the disc is in one direction, as the strength of two waves around it.
        var stretch = Soft<Way>()
        /// How much its outline vibrates.
        var unrest = 0.0

        /// The same way for what is inside.
        var wayInside: Way {
            way + delay.value
        }

        fileprivate var isCalm: Bool {
            way.length < 0.05 && speed.length < 1 && delay.value.length < 0.05 && delay.speed.length < 1 &&
                stretch.value.length < 0.001 && stretch.speed.length < 0.02 && unrest < 0.01
        }
    }

    /// Fast springs need shorter steps.
    private static let longestStep = 1.0 / 240
    /// How far what is inside can be late.
    private static let longestDelay = 5.0
    private static let largestStretch = 0.08
    /// A held disc follows the pointer much closer than others come back to their places.
    private static let grip = 0.17

    /// How long a disc needs back to its place, and how much it reacts to the pointer and to its own speed. All forces
    /// depend on that time, so discs take the same ways and only go faster or slower.
    var feel = MotionKind.follow.standard
    /// Only discs that move are in here.
    private(set) var motions: [BubbleDisc: Movement] = [:]
    /// Where the held disc should have been after the last step.
    private var lastGoal: Way?

    var isMoving: Bool {
        !motions.isEmpty
    }

    subscript(disc: BubbleDisc) -> Movement {
        motions[disc] ?? Movement()
    }

    // MARK: Changes from outside

    /// A disc has a new place to rest, but stays where it is for now and goes there by itself.
    mutating func move(_ disc: BubbleDisc, restsAt new: CGPoint, instead old: CGPoint) {
        guard new != old else {
            return
        }
        motions[disc, default: Movement()].way += Way(old) - Way(new)
    }

    /// Something hits a disc, and gives it a speed in points per second.
    mutating func push(_ disc: BubbleDisc, by speed: Way) {
        motions[disc, default: Movement()].speed += speed
        motions[disc]?.unrest = 1
    }

    /// An app lands on a disc. The direction has a length of 1.
    mutating func bump(_ disc: BubbleDisc, toward direction: Way) {
        push(disc, by: direction * (70 * feel.strength * feel.haste))
    }

    /// Forgets all other discs, because they are no longer there.
    mutating func keep(_ discs: [BubbleDisc]) {
        let known = Set(discs)
        motions = motions.filter { known.contains($0.key) }
    }

    /// Everything is at its place at once, except a disc that the pointer holds.
    mutating func calm(holding held: (disc: BubbleDisc, way: Way)? = nil) {
        motions = [:]
        lastGoal = nil
        if let held {
            motions[held.disc] = Movement(way: held.way)
        }
    }

    // MARK: Steps

    mutating func step(_ bodies: [Body], in room: Room, _ pointer: Pointer?, by seconds: Double) {
        guard seconds > 0, pointer != nil || isMoving else {
            return
        }
        var states = bodies.map { self[$0.disc] }
        let held = pointer?.held.flatMap { held in bodies.firstIndex { $0.disc == held.disc } }
        let goal = held.flatMap { index in pointer?.held.map { room.softened(Way($0.middle), radius: bodies[index].radius) } }
        let start = lastGoal ?? goal
        let count = max((seconds * max(feel.haste, 1) / Self.longestStep).rounded(.up), 1), part = seconds / count
        for number in 1...Int(count) {
            var forces = Forces(count: bodies.count, feel: feel, held: held)
            forces.add(to: states, bodies, in: room)
            if let pointer, held == nil {
                forces.add(pointer, to: states, bodies, during: seconds)
            }
            if let held, let goal, let start {
                let middle = start + (goal - start) * (Double(number) / count)
                let way = middle - Way(bodies[held].rest) - states[held].way
                let pace = Motion.pace(Self.grip)
                forces.pushes[held] = way * (pace * pace) + ((goal - start) / seconds - states[held].speed) * (2 * pace)
            }
            for index in states.indices {
                states[index].advance(forces.pushes[index], forces.squeezes[index] / max(bodies[index].radius, 1), feel, by: part)
            }
        }
        lastGoal = goal
        motions = [:]
        for (body, state) in zip(bodies, states) where !state.isCalm || held.map({ bodies[$0].disc }) == body.disc {
            motions[body.disc] = state
        }
    }

    /// What pushes and pulls the discs at one moment.
    private struct Forces {
        /// In points per second, each second.
        var pushes: [Way]
        /// How far each disc is pressed together, in the direction of a stretch.
        var squeezes: [Way]
        private let pace: Double
        private let haste: Double
        private let strength: Double
        private let held: Int?

        init(count: Int, feel: MotionFeel, held: Int?) {
            pushes = Array(repeating: .zero, count: count)
            squeezes = pushes
            pace = Motion.pace(feel.time)
            haste = feel.haste
            strength = feel.strength
            self.held = held
        }

        mutating func add(to states: [Movement], _ bodies: [Body], in room: Room) {
            for (index, body) in bodies.enumerated() {
                let state = states[index]
                if body.homes.isEmpty {
                    // Every disc hangs on a spring that wants to have it back.
                    let pull: Way = state.way * (pace * pace), brake: Way = state.speed * (2 * pace)
                    pushes[index] -= pull + brake
                } else {
                    // Shared apps are always between their homes, and pull them a bit.
                    let share = 1 / Double(body.homes.count)
                    var way = Way.zero, speed = Way.zero
                    for home in body.homes {
                        way += states[home].way * share
                        speed += states[home].speed * share
                        pushes[home] += (state.way - states[home].way) * (0.4 * pace * pace)
                    }
                    let pace = pace * 1.4
                    let pull: Way = (way - state.way) * (pace * pace), brake: Way = (speed - state.speed) * (2 * pace)
                    pushes[index] += pull + brake
                }
                addWalls(index, state, body, room)
                for other in (index + 1)..<max(bodies.count, index + 1) where !body.belongs(to: other, bodies[other], index) {
                    addContact(index, other, states, bodies, room.gap)
                }
            }
        }

        /// How freely two discs go through each other, from 0 to 1. If one of them is blocked, there may be no way around.
        /// Only what somebody holds always pushes the others.
        private func slip(_ first: Int, _ second: Int, _ states: [Movement], _ bodies: [Body]) -> Double {
            first == held || second == held ? 0 : max(blocked(first, states, bodies), blocked(second, states, bodies))
        }

        /// Whether a disc hardly moves although it is far from its place, from 0 to 1.
        private func blocked(_ index: Int, _ states: [Movement], _ bodies: [Body]) -> Double {
            let homes = bodies[index].homes
            let goal = homes.reduce(Way.zero) { $0 + states[$1].way } / Double(max(homes.count, 1))
            let distance = (states[index].way - goal).length / max(bodies[index].radius, 1)
            guard distance > 0.5 else {
                return 0
            }
            return Smootherstep.value((distance - 0.5) / 0.75) * (1 - Smootherstep.value(states[index].speed.length / (200 * haste)))
        }

        /// Discs that share nothing push each other away as soon as they come closer than they are at rest. Those that
        /// still have to pass each other would only block each other by that, so they go around each other.
        private mutating func addContact(_ first: Int, _ second: Int, _ states: [Movement], _ bodies: [Body], _ gap: Double) {
            let rest = Way(bodies[second].rest) - Way(bodies[first].rest)
            let way = rest + states[second].way - states[first].way
            let distance = max(way.length, 0.001)
            let free = min(bodies[first].radius + bodies[second].radius + gap * 0.5, rest.length - 0.5)
            guard distance < free else {
                return
            }
            let direction = way / distance, overlap = min(free - distance, 30)
            // They also slow each other down, so that nothing shoots away after a deep overlap.
            let separation = ((states[second].speed - states[first].speed) * direction).sum()
            // How far each of them is on the side of the other one where it belongs.
            let along = (direction * rest).sum()
            let hasPassed = Smootherstep.value(2 * along / rest.length)
            let stiffness = haste * haste
            var force = direction * (max(overlap * 1000 * stiffness - separation * 24 * haste, 0) * hasPassed)
            if hasPassed < 1 {
                let side = rest - direction * along, length = side.length
                let turn = length > 0.001 ? side / length : Way(-direction.y, direction.x)
                force += turn * (overlap * 700 * stiffness * (1 - hasPassed))
            }
            force *= 1 - slip(first, second, states, bodies)
            // The smaller one moves more.
            let weights = (bodies[first].radius * bodies[first].radius, bodies[second].radius * bodies[second].radius)
            let share = weights.1 / (weights.0 + weights.1)
            pushes[first] -= force * share * 2
            pushes[second] += force * (1 - share) * 2
            squeezes[first] -= direction.doubled * overlap * 0.5
            squeezes[second] -= direction.doubled * overlap * 0.5
        }

        private mutating func addWalls(_ index: Int, _ state: Movement, _ body: Body, _ room: Room) {
            let reach = body.radius + room.margin
            let sides = [
                (Way(1, 0), body.rest.x - room.area.minX), (Way(-1, 0), room.area.maxX - body.rest.x),
                (Way(0, 1), body.rest.y - room.area.minY), (Way(0, -1), room.area.maxY - body.rest.y)
            ]
            for (inward, rest) in sides {
                let overlap = min(reach, rest) - rest - (state.way * inward).sum()
                if overlap > 0 {
                    let speed = (state.speed * inward).sum()
                    let force = (overlap * 1800 * haste - speed * 40) * haste
                    pushes[index] += inward * max(force, 0)
                    squeezes[index] -= inward.doubled * overlap * 0.5
                }
            }
        }

        /// A pointer that passes takes discs along a bit, as if it went through water. Slow ones hardly feel it.
        mutating func add(_ pointer: Pointer, to states: [Movement], _ bodies: [Body], during seconds: Double) {
            guard pointer.way != .zero else {
                return
            }
            let speed = (pointer.way / seconds).limited(to: 2500)
            for (index, body) in bodies.enumerated() {
                let distance = (Way(pointer.place) - Way(body.rest) - states[index].way).length
                let nearness = 1 - Smootherstep.value((distance - body.radius * 0.5) / (body.radius * 0.5 + 16))
                pushes[index] += speed * (1.4 * strength * haste * nearness)
            }
        }
    }
}

private extension MotionFeel {
    /// How much faster discs go than usual.
    var haste: Double {
        MotionKind.follow.standard.time / max(time, 0.001)
    }
}

private extension BubblePhysics.Body {
    /// Whether one is the home of a bubble that the other one is a part of.
    func belongs(to number: Int, _ other: Self, _ own: Int) -> Bool {
        homes.contains(number) || other.homes.contains(own)
    }
}

private extension BubblePhysics.Movement {
    mutating func advance(_ push: BubblePhysics.Way, _ squeeze: BubblePhysics.Way, _ feel: MotionFeel, by seconds: Double) {
        speed += push * seconds
        way += speed * seconds

        // How fast it would be with the usual springs.
        let usual = speed / feel.haste, pace = usual.length, strength = feel.strength
        let late = (usual * -0.009 * strength).limited(to: BubblePhysics.longestDelay * strength)
        delay.follow(late, time: feel.time * 0.55, for: seconds)

        let along = pace > 0 ? (usual / pace).doubled * (0.08 * strength * pace / (pace + 900)) : .zero
        let longer = (along + squeeze * strength).limited(to: BubblePhysics.largestStretch * strength)
        stretch.follow(longer, time: feel.time * 0.65, for: seconds)

        let goal = min(pace / 500 + squeeze.length * 4, 1)
        unrest += (goal - unrest) * min((goal > unrest ? 12 : 3) * seconds, 1)
    }
}

private extension BubblePhysics.Room {
    /// Beyond the edge, a held disc follows less and less.
    func softened(_ place: BubblePhysics.Way, radius: Double) -> BubblePhysics.Way {
        func soft(_ value: Double, from start: Double, to end: Double) -> Double {
            func beyond(_ way: Double) -> Double {
                50 * (1 - 1 / (way / 90 + 1))
            }
            let start = min(start, (start + end) / 2), end = max(end, start)
            return value < start ? start - beyond(start - value) : value > end ? end + beyond(value - end) : value
        }
        let reach = radius + margin
        return BubblePhysics.Way(
            soft(place.x, from: area.minX + reach, to: area.maxX - reach),
            soft(place.y, from: area.minY + reach, to: area.maxY - reach)
        )
    }
}

extension SIMD2<Double> {
    init(_ point: CGPoint) {
        self.init(point.x, point.y)
    }

    var length: Double {
        (x * x + y * y).squareRoot()
    }

    func limited(to longest: Double) -> Self {
        length > longest ? self * (longest / length) : self
    }

    /// A direction with twice its angle. Waves with two crests look the same after half a turn.
    fileprivate var doubled: Self {
        Self(x * x - y * y, 2 * x * y)
    }
}
