import QuartzCore
import SwiftUI

/// A kind of movement in the settings that can be tuned on its own.
enum MotionKind: String, CaseIterable, Codable, CodingKeyRepresentable {
    // The page
    case lean, highlight, click, page
    // The bubbles
    case follow, place, wave, shine

    /// How strong a movement can be, compared to the standard.
    static let strengths = 0.0...2

    var standard: MotionFeel {
        switch self {
        case .lean: MotionFeel(time: 0.6)
        case .highlight: MotionFeel(time: 0.35)
        case .click: MotionFeel(time: 0.3)
        case .page: MotionFeel(time: 0.45)
        case .follow: MotionFeel(time: 0.7)
        case .place: MotionFeel(time: 0.7)
        case .wave: MotionFeel(time: 9)
        case .shine: MotionFeel(time: 0.6)
        }
    }

    /// How long a movement can take. A wave is slow, because it never ends.
    var times: ClosedRange<Double> {
        self == .wave ? 2...30 : 0.05...1.5
    }

    /// Where its sliders stop in each second, so that the standard is easy to find again.
    var stops: Double {
        self == .wave ? 2 : 20
    }

    /// What goes to a new place goes all the way.
    var hasStrength: Bool {
        self != .place
    }
}

/// How a kind of movement feels.
struct MotionFeel: Codable, Equatable {
    /// How many seconds something needs until it is there.
    var time: Double
    /// How far it goes, or how much of it is visible. 1 is the standard.
    var strength = 1.0

    func limited(for kind: MotionKind) -> MotionFeel {
        MotionFeel(
            time: min(max(time, kind.times.lowerBound), kind.times.upperBound),
            strength: min(max(strength, MotionKind.strengths.lowerBound), MotionKind.strengths.upperBound)
        )
    }
}

/// How everything in the settings moves. Nothing starts or stops with a jerk.
///
/// What somebody can interrupt follows a critically damped spring: it speeds up softly, slows down in time and never goes
/// too far. What goes from one place to another in a fixed time takes the curve with the least jerk. Both apps have the
/// same numbers, see `shared/fixtures/motion-cases.json`.
enum Motion {
    /// What the user has changed.
    static var changes: [MotionKind: MotionFeel] = [:]

    static subscript(kind: MotionKind) -> MotionFeel {
        changes[kind] ?? kind.standard
    }

    /// For something that can get another goal while it still moves.
    static func follow(_ kind: MotionKind) -> Animation {
        .spring(response: self[kind].time, dampingFraction: 1)
    }

    /// For a way that nobody interrupts.
    static func travel(_ kind: MotionKind) -> Animation {
        .timingCurve(leastJerk.0, 0, leastJerk.1, 1, duration: self[kind].time)
    }

    /// How much faster something goes than usual.
    static func haste(of kind: MotionKind) -> Double {
        kind.standard.time / max(self[kind].time, 0.001)
    }

    /// How fast the spring is that needs so much time, in radians per second.
    static func pace(_ time: Double) -> Double {
        2 * .pi / max(time, 0.001)
    }

    /// As steep in the middle as the curve with the least jerk.
    private static let leastJerk = (0.47, 0.53)

    /// From one picture to another one.
    static func fade(_ kind: MotionKind) -> CATransition {
        let fade = CATransition()
        fade.duration = self[kind].time
        fade.timingFunction = CAMediaTimingFunction(controlPoints: Float(leastJerk.0), 0, Float(leastJerk.1), 1)
        return fade
    }

    /// How much something leans toward a pointer that is above it, from -1 to 1. It is nothing at both ends, so it neither
    /// jumps when the pointer comes nor when it goes.
    ///
    /// - Parameter place: From -1 at one end to 1 at the other.
    static func lean(at place: Double) -> Double {
        let place = min(max(place, -1), 1), rest = 1 - place * place
        return place * rest * rest * 3.4939
    }

    /// The same in points, for a pointer that is somewhere in a length. Only half points, because text that rests between two
    /// pixels would be blurred.
    static func lean(to place: CGFloat, in length: CGFloat, reach: CGFloat) -> CGFloat {
        length > 0 ? (lean(at: 2 * place / length - 1) * reach * self[.lean].strength * 2).rounded() / 2 : 0
    }
}

/// A number or a way.
protocol SoftNumber: Equatable {
    static var zero: Self { get }
    var length: Double { get }
    static func + (first: Self, second: Self) -> Self
    static func - (first: Self, second: Self) -> Self
    static func * (number: Self, factor: Double) -> Self
}

extension Double: SoftNumber {
    var length: Double {
        magnitude
    }
}

extension SIMD2: SoftNumber where Scalar == Double {}

/// Follows its goal like a critically damped spring.
struct Soft<Number: SoftNumber>: Equatable {
    var value = Number.zero
    var speed = Number.zero

    /// - Parameter time: How many seconds it needs until it is almost there.
    mutating func follow(_ goal: Number, time: Double, for seconds: Double) {
        let pace = Motion.pace(time), rest = exp(-pace * seconds)
        let distance = value - goal, pull = speed + distance * pace
        value = goal + (distance + pull * seconds) * rest
        speed = (speed - pull * (pace * seconds)) * rest
    }

    /// Like `follow`, but it arrives, because nobody would see the rest of the way.
    /// - Parameters:
    ///   - seconds: Without them, it is there at once.
    ///   - near: How long the rest is.
    mutating func reach(_ goal: Number, time: Double, for seconds: Double?, near: Double) {
        if let seconds {
            follow(goal, time: time, for: seconds)
        }
        if seconds == nil || (value - goal).length < near && speed.length < near * 10 {
            self = Soft(value: goal)
        }
    }
}

extension CASpringAnimation {
    /// Follows the same spring as `Motion.follow`.
    convenience init(keyPath: String, from start: Double, to end: Double, time: Double) {
        self.init(keyPath: keyPath)
        let pace = Motion.pace(time)
        (fromValue, toValue) = (start, end)
        (mass, stiffness, damping) = (1, pace * pace, 2 * pace)
        duration = settlingDuration
    }
}
