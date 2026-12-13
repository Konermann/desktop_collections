import Foundation

enum SwitcherLaunchTargetStrategy: Equatable {
    case applicationBundle
    case workspaceItem
    case invalidDirectory
}

struct SwitcherLaunchTargetResolution: Equatable {
    var strategy: SwitcherLaunchTargetStrategy
    var launchURL: URL
}

enum SwitcherLaunchTargetPolicy {
    static func strategy(for launchURL: URL) -> SwitcherLaunchTargetStrategy {
        resolution(for: launchURL).strategy
    }

    static func resolution(
        for launchURL: URL,
        registeredApplicationURL: (String) -> URL? = { _ in nil }
    ) -> SwitcherLaunchTargetResolution {
        let launchURL = launchURL.standardizedFileURL
        if ApplicationBundlePolicy.isLaunchableApplication(at: launchURL) {
            return SwitcherLaunchTargetResolution(
                strategy: .applicationBundle,
                launchURL: preferredRegisteredApplicationURL(
                    for: launchURL,
                    registeredApplicationURL: registeredApplicationURL
                ) ?? launchURL
            )
        }

        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: launchURL.path, isDirectory: &isDirectory),
           isDirectory.boolValue {
            return SwitcherLaunchTargetResolution(strategy: .invalidDirectory, launchURL: launchURL)
        }
        return SwitcherLaunchTargetResolution(strategy: .workspaceItem, launchURL: launchURL)
    }

    private static func preferredRegisteredApplicationURL(
        for launchURL: URL,
        registeredApplicationURL: (String) -> URL?
    ) -> URL? {
        guard launchURL.pathExtension.caseInsensitiveCompare("app") != .orderedSame,
              let bundleIdentifier = ApplicationBundlePolicy.bundleIdentifier(at: launchURL),
              let registeredURL = registeredApplicationURL(bundleIdentifier)?.standardizedFileURL,
              registeredURL.path != launchURL.path,
              ApplicationBundlePolicy.isLaunchableApplication(at: registeredURL),
              ApplicationBundlePolicy.bundleIdentifier(at: registeredURL) == bundleIdentifier else {
            return nil
        }
        return registeredURL
    }
}
