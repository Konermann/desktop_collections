import Foundation

/// Numbers that follow their goals softly.
struct SoftValues<Key: Hashable, Number: SoftNumber> {
    private var values: [Key: Soft<Number>] = [:]
    /// What is not in here goes back to 0.
    var goals: [Key: Number] = [:]

    subscript(key: Key) -> Number {
        values[key]?.value ?? .zero
    }

    var isMoving: Bool {
        values.contains { $0.value.speed != .zero || $0.value.value != goals[$0.key] ?? .zero } || goals.contains { $0.value != self[$0.key] }
    }

    /// What is new is there at once, and everything else goes there softly.
    mutating func follow(_ goals: [Key: Number]) {
        for (key, goal) in goals where values[key] == nil {
            values[key] = Soft(value: goal)
        }
        self.goals = goals
    }

    /// - Parameter seconds: Without them, every number reaches its goal at once.
    mutating func step(by seconds: Double?, time: Double) {
        for key in Set(values.keys).union(goals.keys) {
            var value = values[key] ?? Soft()
            value.reach(goals[key] ?? .zero, time: time, for: seconds, near: 0.002)
            values[key] = goals[key] == nil && value == Soft() ? nil : value
        }
    }
}
