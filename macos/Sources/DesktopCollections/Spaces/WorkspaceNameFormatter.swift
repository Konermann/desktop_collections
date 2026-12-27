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

    /// Short location code that fits on a switcher tile, for example "M1 D2".
    static func locationCode(displayIndex: Int, desktopNumber: Int) -> String {
        "M\(displayIndex + 1) D\(desktopNumber)"
    }

    static func desktopLabel(number: Int, customName: String?) -> String {
        guard let customName = normalizedName(customName) else {
            return "D\(number)"
        }
        return "D\(number) - \(customName)"
    }

    /// For whole sentences, for example "Desktop 2" or "Desktop 2 (Coding)".
    static func desktopName(number: Int, customName: String?) -> String {
        normalizedName(customName).map { "Desktop \(number) (\($0))" } ?? "Desktop \(number)"
    }
}
