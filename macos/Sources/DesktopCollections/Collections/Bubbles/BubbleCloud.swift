import Foundation

/// The shape of a bubble: discs that flow into each other, with an outline that is always in motion.
///
/// The graphics card draws it, see `CloudShader`. Here, it only answers what is under the pointer.
struct BubbleCloud {
    /// How far two parts reach to flow into each other.
    static let joint: Float = 30
    /// The glow goes this far beyond the outline.
    private static let glow = 30.0

    private(set) var lobes: [CloudLobe] = []
    private(set) var bridges: [CloudBridge] = []
    var color = BubbleColor(hex: 0)
    var opacity: Float = 1
    /// How much it stands out from the others.
    var emphasis: Float = 0
    /// See `BubbleLight`.
    var light = SIMD2<Float>(BubbleLight.rest)
    /// Makes every bubble look different.
    var seed: Float = 0

    mutating func add(_ disc: BubbleLayout.Disc, waves: CloudWaves) {
        lobes.append(CloudLobe(disc, waves))
    }

    /// Goes around two discs in straight lines. The farther they are apart, the narrower it gets.
    mutating func connect(_ first: BubbleLayout.Disc, _ second: BubbleLayout.Disc) {
        let free = first.center.distance(to: second.center) - first.radius - second.radius
        let narrowness = Smootherstep.value(free / 40)
        let neck = min(first.radius, second.radius) * 0.5
        func thinned(_ disc: BubbleLayout.Disc) -> BubbleLayout.Disc {
            let radius = disc.radius * 0.94
            return .init(center: disc.center, radius: radius + (neck - radius) * narrowness)
        }
        if let bridge = CloudBridge(thinned(first), thinned(second), narrowness: Float(narrowness)) {
            bridges.append(bridge)
        }
    }

    /// Whether some of its discs are so far apart that the bridge between them gets narrow.
    var isStretched: Bool {
        bridges.contains { $0.narrowness > 0 }
    }

    /// Lets narrow bridges go behind a disc of another bubble, so that nothing there seems to belong to this one.
    mutating func cover(with disc: BubbleLayout.Disc, waves: @autoclosure () -> CloudWaves) {
        for index in bridges.indices where bridges[index].isNear(disc) {
            bridges[index].covers.append(CloudLobe(disc, waves()))
        }
    }

    /// How far a point is inside. Less than 0 for a point outside.
    func depth(at point: CGPoint) -> Double {
        let point = SIMD2(Float(point.x), Float(point.y))
        let depths = lobes.map { $0.depth(at: point) } + bridges.filter { !$0.isCovered(at: point) }.map { $0.depth(at: point) }
        return Double(depths.reduce(-1000, Self.joined))
    }

    /// The larger one of two depths, but without an edge where they meet.
    private static func joined(_ first: Float, _ second: Float) -> Float {
        let near = max(joint - abs(first - second), 0) / joint
        return max(first, second) + near * near * joint * 0.25
    }

    /// Writes the numbers that the shader reads, in the same order.
    /// - Parameter pull: How far its outline comes closer to the pointer.
    func write(to numbers: inout [SIMD4<Float>], pull: Double) {
        let reach = Self.glow + pull
        let frame = lobes.reduce(CGRect.null) { $0.union($1.frame) }.insetBy(dx: -reach, dy: -reach)
        numbers.append(SIMD4(color.components, opacity))
        // The second color goes into both directions, so that neighbors do not become more similar.
        numbers.append(SIMD4(color.turned(by: Int(seed).isMultiple(of: 2) ? 0.45 : -0.45), emphasis))
        numbers.append(SIMD4(light.x, light.y, seed, 0))
        numbers.append(SIMD4(Float(frame.minX), Float(frame.minY), Float(frame.maxX), Float(frame.maxY)))
        numbers.append(SIMD4(Float(lobes.count), Float(bridges.count), Float(bridges.map(\.covers.count).reduce(0, +)), 0))
        for lobe in lobes {
            numbers += lobe.numbers
        }
        for bridge in bridges {
            numbers += bridge.numbers
        }
        for (index, bridge) in bridges.enumerated() {
            for cover in bridge.covers {
                numbers += cover.numbers
                numbers[numbers.count - 1].z = Float(index)
                numbers[numbers.count - 1].w = bridge.narrowness
            }
        }
    }
}

/// The light on a bubble. It shows where the light comes from, and is as long as there is much of it, up to 1.
enum BubbleLight {
    /// From the upper left, as long as there is no pointer.
    static let rest = SIMD2(-0.5524, -0.8336)

    /// It comes from the pointer. Close to the middle of the bubble it fades, because it has no direction there. With the
    /// same strength everywhere, the reflection would jump to the other side.
    static func goal(from pointer: SIMD2<Double>?, on disc: BubbleLayout.Disc) -> SIMD2<Double> {
        guard let pointer else {
            return rest
        }
        let way = pointer - SIMD2(disc.center), half = disc.radius / 2
        return way * (1 / max((way * way).sum() + half * half, 0.001).squareRoot())
    }
}

/// Two, three and five waves around an outline, each with its own strength and angle.
struct CloudWaves {
    fileprivate var two: SIMD2<Float>
    fileprivate let three: SIMD2<Float>
    fileprivate let five: SIMD2<Float>

    /// - Parameters:
    ///   - seed: Makes every outline look different.
    ///   - strength: How high the waves are.
    ///   - motion: A disc gets longer in the direction in which it moves, and its waves get higher if something touches it.
    init(seed: Double, time: Double, strength: Double = 1, _ motion: BubblePhysics.Movement = .init()) {
        func wave(_ height: Double, _ angle: Double) -> SIMD2<Float> {
            let height = height * strength
            return SIMD2(Float(height * cos(angle)), Float(height * sin(angle)))
        }
        two = wave(0.014, seed * 1.7 + time * 0.50) + SIMD2<Float>(motion.stretch.value)
        three = wave(0.011, seed * 2.9 - time * 0.62) + wave(0.009 * motion.unrest * cos(time * 5), seed * 5.3)
        five = wave(0.005, seed * 4.1 + time * 0.80) + wave(0.003 * motion.unrest * sin(time * 8), seed * 3.1)
    }
}

/// A disc with waves around it.
struct CloudLobe {
    private let center: SIMD2<Float>
    private let radius: Float
    private let waves: CloudWaves

    fileprivate init(_ disc: BubbleLayout.Disc, _ waves: CloudWaves) {
        center = SIMD2(Float(disc.center.x), Float(disc.center.y))
        radius = Float(disc.radius)
        self.waves = waves
    }

    /// With its waves, and the soft corner between two parts.
    fileprivate var frame: CGRect {
        let reach = Double(-radius) * 1.25
        return CGRect(x: Double(center.x), y: Double(center.y), width: 0, height: 0).insetBy(dx: reach, dy: reach)
    }

    fileprivate var numbers: [SIMD4<Float>] {
        [
            SIMD4(center.x, center.y, radius, 0),
            SIMD4(waves.two.x, waves.two.y, waves.three.x, waves.three.y),
            SIMD4(waves.five.x, waves.five.y, 0, 0)
        ]
    }

    fileprivate func depth(at point: SIMD2<Float>) -> Float {
        let way = point - center
        let length = max((way.x * way.x + way.y * way.y).squareRoot(), 0.001)
        // The angle of each wave follows from the one before, without any trigonometry.
        func turned(_ first: SIMD2<Float>, by second: SIMD2<Float>) -> SIMD2<Float> {
            SIMD2(first.x * second.x - first.y * second.y, first.y * second.x + first.x * second.y)
        }
        let one = way / length, two = turned(one, by: one), three = turned(two, by: one), five = turned(three, by: two)
        let wave = (waves.two * two + waves.three * three + waves.five * five).sum()
        return radius * (1 + wave) - length
    }
}

/// The straight outline around two discs of different sizes.
struct CloudBridge {
    private let start: SIMD2<Float>
    private let way: SIMD2<Float>
    private let square: Float
    private let startRadius: Float
    private let endRadius: Float
    private let slope: SIMD2<Float>
    /// 0 between discs that touch, and 1 as soon as it is as narrow as it gets.
    fileprivate let narrowness: Float
    /// Discs of other bubbles that are in front of it. The narrower it is, the less of it is visible there.
    fileprivate var covers: [CloudLobe] = []

    /// Nothing if one disc is inside the other one.
    fileprivate init?(_ first: BubbleLayout.Disc, _ second: BubbleLayout.Disc, narrowness: Float) {
        self.narrowness = narrowness
        start = SIMD2(Float(first.center.x), Float(first.center.y))
        way = SIMD2(Float(second.center.x), Float(second.center.y)) - start
        square = way.x * way.x + way.y * way.y
        startRadius = Float(first.radius)
        endRadius = Float(second.radius)
        let difference = startRadius - endRadius
        guard square > difference * difference + 1 else {
            return nil
        }
        slope = SIMD2((square - difference * difference).squareRoot(), difference)
    }

    fileprivate var numbers: [SIMD4<Float>] {
        [SIMD4(start.x, start.y, way.x, way.y), SIMD4(slope.x, slope.y, startRadius, endRadius)]
    }

    /// Whether it is narrow, and goes across a disc with its waves.
    fileprivate func isNear(_ disc: BubbleLayout.Disc) -> Bool {
        narrowness > 0 && depth(at: SIMD2(Float(disc.center.x), Float(disc.center.y))) > -1.1 * Float(disc.radius)
    }

    fileprivate func isCovered(at point: SIMD2<Float>) -> Bool {
        narrowness > 0.5 && covers.contains { $0.depth(at: point) > 0 }
    }

    fileprivate func depth(at point: SIMD2<Float>) -> Float {
        let from = point - start, to = from - way
        let along = (from * way).sum() / square, side = abs(from.x * way.y - from.y * way.x) / square
        let position = slope.x * along - slope.y * side
        if position < 0 {
            return startRadius - (from * from).sum().squareRoot()
        }
        if position > slope.x {
            return endRadius - (to * to).sum().squareRoot()
        }
        return startRadius - slope.x * side - slope.y * along
    }
}

/// Starts and ends without a jerk.
enum Smootherstep {
    static func value(_ progress: Double) -> Double {
        let t = min(max(progress, 0), 1)
        return t * t * t * (t * (t * 6 - 15) + 10)
    }
}
