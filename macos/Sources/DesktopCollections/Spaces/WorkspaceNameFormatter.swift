import Foundation

enum WorkspaceNameFormatter {
    static func normalizedName(_ name: String?) -> String? {
        guard let name else {
            return nil
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func monitorLabel(
        index: Int,
        systemName: String,
        customName: String?,
        includeSystemNameForCustom: Bool
    ) -> String {
        let identifier = "Display \(index + 1)"
        guard let customName = normalizedName(customName) else {
            return "\(identifier) - \(systemName)"
        }
        guard includeSystemNameForCustom,
              customName.localizedCaseInsensitiveCompare(systemName) != .orderedSame else {
            return "\(identifier) - \(customName)"
        }
        return "\(identifier) - \(customName) (\(systemName))"
    }

    /// For example "Desktop 2 (Coding)" or "Desktops 1, 4 and 7". The names belong to the numbers.
    static func desktops(_ numbers: [Int], names: [String: String] = [:]) -> String {
        let desktops = numbers.map { number in
            normalizedName(names[String(number)]).map { "\(number) (\($0))" } ?? String(number)
        }
        guard let last = desktops.last else {
            return ""
        }
        return desktops.count == 1 ? "Desktop \(last)" :
            "Desktops \(desktops.dropLast().joined(separator: ", ")) and \(last)"
    }
}
