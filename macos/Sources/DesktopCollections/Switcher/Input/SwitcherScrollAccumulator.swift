import CoreGraphics
import Foundation

struct SwitcherScrollAccumulator {
    static let defaultPreciseStepThreshold: CGFloat = 32

    private let preciseStepThreshold: CGFloat
    private var accumulatedPreciseDelta: CGFloat = 0

    init(preciseStepThreshold: CGFloat = SwitcherScrollAccumulator.defaultPreciseStepThreshold) {
        self.preciseStepThreshold = max(1, preciseStepThreshold)
    }

    mutating func reset() {
        accumulatedPreciseDelta = 0
    }

    mutating func stepCount(
        deltaX: CGFloat,
        deltaY: CGFloat,
        hasPreciseDeltas: Bool,
        isMomentum: Bool,
        shouldResetGesture: Bool = false
    ) -> Int {
        if shouldResetGesture {
            accumulatedPreciseDelta = 0
        }
        guard !isMomentum else {
            return 0
        }

        let dominantDelta = abs(deltaX) > abs(deltaY) ? deltaX : -deltaY
        guard dominantDelta != 0 else {
            return 0
        }

        guard hasPreciseDeltas else {
            accumulatedPreciseDelta = 0
            return dominantDelta > 0 ? 1 : -1
        }

        // Discard opposing carryover when the user reverses scroll direction.
        if (accumulatedPreciseDelta > 0 && dominantDelta < 0) ||
            (accumulatedPreciseDelta < 0 && dominantDelta > 0) {
            accumulatedPreciseDelta = 0
        }

        accumulatedPreciseDelta += dominantDelta
        let steps = Int((accumulatedPreciseDelta / preciseStepThreshold).rounded(.towardZero))
        if steps != 0 {
            accumulatedPreciseDelta -= CGFloat(steps) * preciseStepThreshold
        }
        return steps
    }
}
