import Foundation

enum SwitcherPlacementCacheKey {
    static func make(
        generation: Int,
        configuration: DesktopConfiguration,
        processID: pid_t
    ) -> String {
        let assignments = configuration.assignments
            .sorted { lhs, rhs in lhs.key < rhs.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ",")
        return "\(generation):\(configuration.id.uuidString):\(processID):\(assignments)"
    }
}
