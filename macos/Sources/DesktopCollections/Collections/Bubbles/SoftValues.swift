import Foundation

/// Numbers that follow their goals softly.
struct SoftValues<Key: Hashable> {
    private var values: [Key: Double] = [:]
    /// What is not in here goes back to 0.
    var goals: [Key: Double] = [:]

    subscript(key: Key) -> Double {
        values[key] ?? 0
    }

    var isMoving: Bool {
        values.contains { $0.value != goals[$0.key] ?? 0 } || goals.contains { $0.value != values[$0.key] ?? 0 }
    }

    /// - Parameter seconds: Without them, every number reaches its goal at once.
    mutating func step(by seconds: Double?) {
        let share = seconds.map { 1 - exp(-$0 * 14) } ?? 1
        for key in Set(values.keys).union(goals.keys) {
            let goal = goals[key] ?? 0
            let value = self[key] + (goal - self[key]) * share
            if abs(goal - value) > 0.003 {
                values[key] = value
            } else {
                values[key] = goal == 0 ? nil : goal
            }
        }
    }
}
