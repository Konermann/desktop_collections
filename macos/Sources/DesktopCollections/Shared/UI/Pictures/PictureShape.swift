import Foundation

/// A part of a small drawing. The Linux app draws the same ones.
struct PictureShape {
    enum Kind {
        case box(CGRect, radius: Double)
        case outline(CGRect, radius: Double, isDashed: Bool)
        /// Leaves the first point downwards and arrives at the second one from above, if the progress is 1.
        case line(CGPoint, CGPoint, progress: Double)
        /// Centered at a point.
        case text(String, CGPoint)
    }

    enum Color {
        /// Quick Access, or the app that the picture is about.
        case special
        case firstCollection
        case secondCollection
        /// The background of a switcher.
        case panel
        case ink
    }

    let kind: Kind
    let color: Color
    var opacity = 1.0
}

/// A moment in a scene, with everything that can happen in it.
struct PictureTime {
    let seconds: Double

    /// Goes from 0 to 1.
    func step(_ start: Double, _ duration: Double = 0.4) -> Double {
        Smootherstep.value((seconds - start) / duration)
    }

    /// Goes away when the scene starts, and comes back at some time. A picture that does not move shows the result.
    func again(at start: Double, _ duration: Double = 0.4) -> Double {
        1 - step(0.1, 0.35) + step(start, duration)
    }

    /// Somebody presses something.
    func press(at start: Double) -> Double {
        step(start, 0.16) - step(start + 0.16, 0.26)
    }
}

extension CGRect {
    /// - Parameter progress: 0 for this one, 1 for the other one.
    func moved(toward end: CGRect, by progress: Double) -> CGRect {
        func between(_ start: Double, _ end: Double) -> Double {
            start + (end - start) * progress
        }
        return CGRect(
            x: between(minX, end.minX),
            y: between(minY, end.minY),
            width: between(width, end.width),
            height: between(height, end.height)
        )
    }

    /// Around the same center.
    func resized(by factor: Double) -> CGRect {
        insetBy(dx: width * (1 - factor) / 2, dy: height * (1 - factor) / 2)
    }
}
