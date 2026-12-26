import Foundation

enum RoutedApplicationPathPolicy {
    private static let ownBundleIdentifier = "io.github.konermann.desktopcollections"
    private static let runtimeIdentifierPrefix = "__desktopcollections_runtime_pid__:"

    /// Links must never come back to this app, not even through another copy of it.
    static func isDesktopCollections(_ applicationURL: URL) -> Bool {
        ApplicationBundlePolicy.bundleIdentifier(at: applicationURL.standardizedFileURL) == ownBundleIdentifier
    }

    /// The same for an app and for a link to it. The Safari in Applications is such a link.
    static func key(for applicationURL: URL) -> String {
        applicationURL.resolvingSymlinksInPath().path.lowercased()
    }

    static func matches(referenceID: String, applicationURL: URL) -> Bool {
        let applicationURL = applicationURL.standardizedFileURL
        let stableID = stableID(from: referenceID)

        if stableID.hasPrefix("/") {
            guard URL(fileURLWithPath: stableID).standardizedFileURL.path == applicationURL.path else {
                return false
            }
            // A bundle path alone cannot distinguish an app from a replacement
            // installed at the same location. Bundled apps must use their bundle ID.
            return ApplicationBundlePolicy.bundleIdentifier(at: applicationURL) == nil
        }

        guard let bundleIdentifier = ApplicationBundlePolicy.bundleIdentifier(at: applicationURL) else {
            return false
        }
        return bundleIdentifier == stableID
    }

    static func canonicalReferenceID(for applicationURL: URL, fallbackID: String) -> String {
        ApplicationBundlePolicy.bundleIdentifier(at: applicationURL.standardizedFileURL) ??
            stableID(from: fallbackID)
    }

    private static func stableID(from referenceID: String) -> String {
        guard referenceID.hasPrefix(runtimeIdentifierPrefix) else {
            return referenceID
        }
        let remainder = referenceID.dropFirst(runtimeIdentifierPrefix.count)
        guard let separator = remainder.firstIndex(of: ":") else {
            return referenceID
        }
        let stableID = remainder[remainder.index(after: separator)...]
        return stableID.isEmpty ? referenceID : String(stableID)
    }
}
