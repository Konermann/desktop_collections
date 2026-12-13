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
        let identifier = "M\(index + 1)"
        guard let customName = normalizedName(customName) else {
            return "\(identifier) - \(systemName)"
        }
        guard includeSystemNameForCustom,
              customName.localizedCaseInsensitiveCompare(systemName) != .orderedSame else {
            return "\(identifier) - \(customName)"
        }
        return "\(identifier) - \(customName) (\(systemName))"
    }

    static func desktopLabel(number: Int, customName: String?) -> String {
        guard let customName = normalizedName(customName) else {
            return "D\(number)"
        }
        return "D\(number) - \(customName)"
    }
}
