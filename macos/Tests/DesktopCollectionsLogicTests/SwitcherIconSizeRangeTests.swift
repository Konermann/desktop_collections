import Foundation

func testSwitcherIconSizeRangeNormalization() throws {
    let normalized = SwitcherIconSizeRange(minimum: 1.30, maximum: 0.70)
        .normalized(for: .usage)
    try expect(normalized.minimum == 1, "the lower sizing handle must not exceed 1x")
    try expect(normalized.maximum == 1, "the upper sizing handle must not fall below 1x")

    let bounded = SwitcherIconSizeRange(minimum: 0.01, maximum: 4.80)
        .normalized(for: .usage)
    try expect(bounded.minimum == 0.10, "usage sizing should support the requested 0.10x lower bound")
    try expect(bounded.maximum == 3.00, "usage sizing should support the requested 3.00x upper bound")

    let fitBounded = SwitcherIconSizeRange(minimum: 0.10, maximum: 4.80)
        .normalized(for: .fitToSpace)
    try expect(fitBounded.minimum == 0.50, "fit-to-space sizing should keep labels legible at its lower bound")
    try expect(fitBounded.maximum == 3.00, "fit-to-space sizing should support a 3.00x upper bound")

    let quantized = SwitcherIconSizeRange(minimum: 0.73, maximum: 1.27)
        .normalized(for: .usage)
    try expect(quantized.minimum == 0.75, "minimum icon sizing should use 0.05x steps")
    try expect(quantized.maximum == 1.25, "maximum icon sizing should use 0.05x steps")
}
