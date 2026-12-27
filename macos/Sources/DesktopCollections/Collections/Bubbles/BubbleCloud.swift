import Foundation

/// A soft shape: discs that flow into each other, with an outline that is always in motion.
struct BubbleCloud {
    /// The outline fades over this distance to both sides.
    static let edge: Float = 9
    /// How far two parts reach to flow into each other.
    private static let joint: Float = 30
    /// How far the pointer attracts the outline.
    private static let pullWidth: Float = 52

    private(set) var lobes: [CloudLobe] = []
    private(set) var bridges: [CloudBridge] = []
    var color = SIMD3<Float>()
    /// How visible the inside and the outline are.
    var strength: Float = 0
    var rim: Float = 0
    var pointer = CGPoint.zero
    /// How much the outline comes closer to the pointer.
    var pull: Float = 0

    mutating func add(_ disc: BubbleLayout.Disc, waves: CloudWaves) {
        lobes.append(CloudLobe(disc, waves))
    }

    /// Goes around two discs in straight lines. The farther they are apart, the thinner it gets.
    mutating func connect(_ first: BubbleLayout.Disc, _ second: BubbleLayout.Disc) {
        let free = first.center.distance(to: second.center) - first.radius - second.radius
        let thinness = Smootherstep.value(free / 40)
        let neck = min(first.radius, second.radius) * 0.5
        func thinned(_ disc: BubbleLayout.Disc) -> BubbleLayout.Disc {
            let radius = disc.radius * 0.94
            return .init(center: disc.center, radius: radius + (neck - radius) * thinness)
        }
        if let bridge = CloudBridge(thinned(first), thinned(second)) {
            bridges.append(bridge)
        }
    }

    /// How far a point is inside. Less than 0 for a point outside.
    func depth(at point: CGPoint) -> Double {
        var depth: Float = 0
        withUnsafeMutablePointer(to: &depth) {
            measure(UnsafeMutableBufferPointer(start: $0, count: 1), x: Float(point.x), step: 0, y: Float(point.y))
        }
        return Double(depth)
    }

    /// The same for a row of points at once.
    func measure(_ depths: UnsafeMutableBufferPointer<Float>, x: Float, step: Float, y: Float) {
        depths.update(repeating: -1000)
        for lobe in lobes {
            lobe.join(depths, x: x, step: step, y: y, joint: Self.joint)
        }
        for bridge in bridges {
            bridge.join(depths, x: x, step: step, y: y, joint: Self.joint)
        }
        guard pull > 0 else {
            return
        }
        let pointerX = Float(pointer.x), dy = (y - Float(pointer.y)) / Self.pullWidth
        for index in depths.indices {
            let dx = (x + Float(index) * step - pointerX) / Self.pullWidth
            let near = 1 / (1 + dx * dx + dy * dy)
            depths[index] += pull * near * near
        }
    }

    /// Everything that is visible of it.
    var frame: CGRect {
        let reach = Double(Self.edge + Self.joint / 4 + pull)
        return lobes.reduce(CGRect.null) { $0.union($1.frame.insetBy(dx: -reach, dy: -reach)) }
    }
}

/// Two, three and five waves around an outline, each with its own strength and angle.
struct CloudWaves {
    fileprivate let two: SIMD2<Float>
    fileprivate let three: SIMD2<Float>
    fileprivate let five: SIMD2<Float>

    /// - Parameter seed: Makes every outline look different.
    init(seed: Double, time: Double) {
        func wave(_ strength: Double, _ angle: Double) -> SIMD2<Float> {
            SIMD2(Float(strength * cos(angle)), Float(strength * sin(angle)))
        }
        two = wave(0.030, seed * 1.7 + time * 0.50)
        three = wave(0.026, seed * 2.9 - time * 0.62)
        five = wave(0.016, seed * 4.1 + time * 0.80)
    }
}

/// A disc with waves around it.
struct CloudLobe {
    private let x: Float
    private let y: Float
    private let radius: Float
    private let waves: CloudWaves

    fileprivate init(_ disc: BubbleLayout.Disc, _ waves: CloudWaves) {
        x = Float(disc.center.x)
        y = Float(disc.center.y)
        radius = Float(disc.radius)
        self.waves = waves
    }

    fileprivate var frame: CGRect {
        CGRect(x: Double(x), y: Double(y), width: 0, height: 0).insetBy(dx: Double(-radius) * 1.08, dy: Double(-radius) * 1.08)
    }

    fileprivate func join(_ depths: UnsafeMutableBufferPointer<Float>, x: Float, step: Float, y: Float, joint: Float) {
        let (a2, b2, a3, b3, a5, b5) = (waves.two.x, waves.two.y, waves.three.x, waves.three.y, waves.five.x, waves.five.y)
        let radius = radius, left = x - self.x, dy = y - self.y
        for index in depths.indices {
            let dx = left + Float(index) * step
            let length = (dx * dx + dy * dy).squareRoot()
            let inverse = 1 / max(length, 0.001)
            // The angle of each wave follows from the one before, without any trigonometry.
            let c = dx * inverse, s = dy * inverse
            let c2 = c * c - s * s, s2 = 2 * c * s
            let c3 = c2 * c - s2 * s, s3 = s2 * c + c2 * s
            let c5 = c3 * c2 - s3 * s2, s5 = s3 * c2 + c3 * s2
            let wave = a2 * c2 + b2 * s2 + a3 * c3 + b3 * s3 + a5 * c5 + b5 * s5
            depths[index] = joined(depths[index], radius * (1 + wave) - length, joint)
        }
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

    /// Nothing if one disc is inside the other one.
    fileprivate init?(_ first: BubbleLayout.Disc, _ second: BubbleLayout.Disc) {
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

    fileprivate func join(_ depths: UnsafeMutableBufferPointer<Float>, x: Float, step: Float, y: Float, joint: Float) {
        let (wayX, wayY, slopeX, slopeY) = (way.x, way.y, slope.x, slope.y)
        let (square, startRadius, endRadius) = (square, startRadius, endRadius)
        let inverse = 1 / square, left = x - start.x, dy = y - start.y
        for index in depths.indices {
            let dx = left + Float(index) * step
            let along = (dx * wayX + dy * wayY) * inverse
            let side = abs(dx * wayY - dy * wayX) * inverse
            let position = slopeX * along - slopeY * side
            let far = side * side + along * along
            let fromStart = (square * far).squareRoot() - startRadius
            let fromEnd = (square * max(far + 1 - 2 * along, 0)).squareRoot() - endRadius
            let fromSide = slopeX * side + slopeY * along - startRadius
            let distance = position < 0 ? fromStart : position > slopeX ? fromEnd : fromSide
            depths[index] = joined(depths[index], -distance, joint)
        }
    }
}

/// The larger one of two depths, but without an edge where they meet.
@inline(__always)
private func joined(_ first: Float, _ second: Float, _ joint: Float) -> Float {
    let near = max(joint - abs(first - second), 0) / joint
    return max(first, second) + near * near * joint * 0.25
}

/// Starts and ends without a jerk.
enum Smootherstep {
    static func value(_ progress: Double) -> Double {
        let t = min(max(progress, 0), 1)
        return t * t * t * (t * (t * 6 - 15) + 10)
    }
}
