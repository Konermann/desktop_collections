import Foundation

enum SwitcherLaunchTargetStrategy: Equatable {
    case applicationBundle
    case workspaceItem
    case invalidDirectory
}

enum SwitcherLaunchTargetPolicy {
    static func strategy(for launchURL: URL) -> SwitcherLaunchTargetStrategy {
        let launchURL = launchURL.standardizedFileURL
        if ApplicationBundlePolicy.isLaunchableApplication(at: launchURL) {
            return .applicationBundle
        }

        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: launchURL.path, isDirectory: &isDirectory),
           isDirectory.boolValue {
            return .invalidDirectory
        }
        return .workspaceItem
    }
}
