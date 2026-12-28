import Foundation

struct SwitcherIconSizeRange: Codable, Equatable {
    private static let stepsPerUnit = 20.0
    static let normalScale = 1.00
    static let step = 1.0 / stepsPerUnit
    static let defaultUsage = SwitcherIconSizeRange(minimum: 0.70, maximum: 1.30)
    static let defaultFitToSpace = SwitcherIconSizeRange(minimum: 1.00, maximum: 2.00)

    var minimum: Double
    var maximum: Double

    func normalized(for purpose: SwitcherIconSizingPurpose) -> SwitcherIconSizeRange {
        let fallback = purpose.defaultRange
        let finiteMinimum = minimum.isFinite ? minimum : fallback.minimum
        let finiteMaximum = maximum.isFinite ? maximum : fallback.maximum
        return SwitcherIconSizeRange(
            minimum: Self.quantized(min(max(finiteMinimum, purpose.allowedMinimum), Self.normalScale)),
            maximum: Self.quantized(min(max(finiteMaximum, Self.normalScale), purpose.allowedMaximum))
        )
    }

    private static func quantized(_ value: Double) -> Double {
        (value * stepsPerUnit).rounded() / stepsPerUnit
    }
}

extension SwitcherIconSizeRange {
    /// For people, for example "70% to 130%".
    var text: String {
        [minimum, maximum].map { "\(Int(($0 * 100).rounded()))%" }.joined(separator: " to ")
    }
}

enum SwitcherIconSizingPurpose {
    case usage
    case fitToSpace

    var allowedMinimum: Double {
        switch self {
        case .usage: 0.10
        case .fitToSpace: 0.50
        }
    }

    var allowedMaximum: Double { 3.00 }

    var defaultRange: SwitcherIconSizeRange {
        switch self {
        case .usage: .defaultUsage
        case .fitToSpace: .defaultFitToSpace
        }
    }
}
