import Foundation

func testSwitcherIconSizeRangeNormalization() throws {
    let normalized = SwitcherIconSizeRange(minimum: 1.30, maximum: 0.70).normalized
    try expect(normalized.minimum == 1, "the lower sizing handle must not exceed 1x")
    try expect(normalized.maximum == 1, "the upper sizing handle must not fall below 1x")

    let bounded = SwitcherIconSizeRange(minimum: 0.12, maximum: 4.80).normalized
    try expect(bounded.minimum == 0.60, "minimum icon sizing should stay above the safe lower bound")
    try expect(bounded.maximum == 1.40, "maximum icon sizing should stay below the safe upper bound")

    let quantized = SwitcherIconSizeRange(minimum: 0.73, maximum: 1.27).normalized
    try expect(quantized.minimum == 0.75, "minimum icon sizing should use 0.05x steps")
    try expect(quantized.maximum == 1.25, "maximum icon sizing should use 0.05x steps")
}
