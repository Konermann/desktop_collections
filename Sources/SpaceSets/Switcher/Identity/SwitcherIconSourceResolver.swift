import Foundation

enum SwitcherIconSourceResolver {
    static func preferredPath(
        for item: SwitcherItem,
        fileExists: (String) -> Bool = FileManager.default.fileExists(atPath:)
    ) -> String? {
        let candidatePaths = [item.iconPath, item.launchURL?.path, item.id]
        return candidatePaths.compactMap { $0 }.first(where: fileExists)
    }
}
