import CoreGraphics
import Foundation

func testSwitcherScrollAccumulatorTrackpadAccumulatesAndCarriesRemainder() throws {
    var accumulator = SwitcherScrollAccumulator(preciseStepThreshold: 32)

    try expect(
        accumulator.stepCount(deltaX: 16, deltaY: 0, hasPreciseDeltas: true, isMomentum: false) == 0,
        "partial precise scroll should not step early"
    )
    try expect(
        accumulator.stepCount(deltaX: 16, deltaY: 0, hasPreciseDeltas: true, isMomentum: false) == 1,
        "reaching the precise threshold should emit one step"
    )
    try expect(
        accumulator.stepCount(deltaX: 50, deltaY: 0, hasPreciseDeltas: true, isMomentum: false) == 1,
        "50 pt scroll should emit one step and keep 18 pt remainder"
    )
    try expect(
        accumulator.stepCount(deltaX: 14, deltaY: 0, hasPreciseDeltas: true, isMomentum: false) == 1,
        "18 pt remainder plus 14 pt should emit the next step"
    )
    try expect(
        accumulator.stepCount(deltaX: 0, deltaY: -32, hasPreciseDeltas: true, isMomentum: false) == 1,
        "negative vertical delta should advance forward"
    )
    try expect(
        accumulator.stepCount(deltaX: 0, deltaY: 32, hasPreciseDeltas: true, isMomentum: false) == -1,
        "positive vertical delta should step backward"
    )
    try expect(
        accumulator.stepCount(deltaX: 35, deltaY: 10, hasPreciseDeltas: true, isMomentum: false) == 1,
        "dominant horizontal delta should win over smaller vertical delta"
    )
}

func testSwitcherScrollAccumulatorReversalMomentumAndGestureReset() throws {
    var accumulator = SwitcherScrollAccumulator(preciseStepThreshold: 32)

    try expect(
        accumulator.stepCount(deltaX: 24, deltaY: 0, hasPreciseDeltas: true, isMomentum: false) == 0,
        "initial partial delta should accumulate"
    )
    try expect(
        accumulator.stepCount(deltaX: 40, deltaY: 0, hasPreciseDeltas: true, isMomentum: true) == 0,
        "momentum scroll events should be ignored"
    )
    try expect(
        accumulator.stepCount(deltaX: -20, deltaY: 0, hasPreciseDeltas: true, isMomentum: false) == 0,
        "direction reversal should discard opposing carryover instead of cancelling against it"
    )
    try expect(
        accumulator.stepCount(deltaX: -12, deltaY: 0, hasPreciseDeltas: true, isMomentum: false) == -1,
        "continued reverse scroll should complete the step from the reversal point"
    )

    _ = accumulator.stepCount(deltaX: 24, deltaY: 0, hasPreciseDeltas: true, isMomentum: false)
    try expect(
        accumulator.stepCount(
            deltaX: 12,
            deltaY: 0,
            hasPreciseDeltas: true,
            isMomentum: false,
            shouldResetGesture: true
        ) == 0,
        "gesture reset should clear prior carryover before accumulating"
    )

    accumulator.reset()
    try expect(
        accumulator.stepCount(deltaX: 20, deltaY: 0, hasPreciseDeltas: true, isMomentum: false) == 0,
        "explicit reset should clear accumulated delta"
    )
}

func testSwitcherScrollAccumulatorDiscreteWheelStepsOncePerDetent() throws {
    var accumulator = SwitcherScrollAccumulator(preciseStepThreshold: 32)

    _ = accumulator.stepCount(deltaX: 28, deltaY: 0, hasPreciseDeltas: true, isMomentum: false)
    try expect(
        accumulator.stepCount(deltaX: 0, deltaY: -1, hasPreciseDeltas: false, isMomentum: false) == 1,
        "discrete downward wheel detent should step forward once"
    )
    try expect(
        accumulator.stepCount(deltaX: 0, deltaY: 5, hasPreciseDeltas: false, isMomentum: false) == -1,
        "discrete upward wheel detent should step backward once regardless of delta magnitude"
    )
    try expect(
        accumulator.stepCount(deltaX: 10, deltaY: 0, hasPreciseDeltas: true, isMomentum: false) == 0,
        "discrete wheel step should have cleared prior precise carryover"
    )
}
