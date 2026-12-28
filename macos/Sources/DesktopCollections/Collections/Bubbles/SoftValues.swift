import Foundation

/// Numbers that follow their goals softly.
struct SoftValues<Key: Hashable> {
    private var values: [Key: Soft<Double>] = [:]
    /// What is not in here goes back to 0.
    var goals: [Key: Double] = [:]

    subscript(key: Key) -> Double {
        values[key]?.value ?? 0
    }

    var isMoving: Bool {
        values.contains { $0.value.speed != 0 || $0.value.value != goals[$0.key] ?? 0 } || goals.contains { $0.value != self[$0.key] }
    }

    /// - Parameter seconds: Without them, every number reaches its goal at once.
    mutating func step(by seconds: Double?, time: Double) {
        for key in Set(values.keys).union(goals.keys) {
            let goal = goals[key] ?? 0
            var value = values[key] ?? Soft()
            if let seconds {
                value.follow(goal, time: time, for: seconds)
            }
            // Nobody would see the rest of the way.
            if seconds == nil || abs(goal - value.value) < 0.002, abs(value.speed) < 0.02 || seconds == nil {
                values[key] = goal == 0 ? nil : Soft(value: goal)
            } else {
                values[key] = value
            }
        }
    }
}
