import Foundation

enum RoutedApplicationPathPolicy {
    private static let runtimeIdentifierPrefix = "__desktopcollections_runtime_pid__:"
    private static let maximumInfoPlistBytes: UInt64 = 4_194_304

    static func matches(referenceID: String, applicationURL: URL) -> Bool {
        let applicationURL = applicationURL.standardizedFileURL
        let stableID = stableID(from: referenceID)

        if stableID.hasPrefix("/") {
            guard URL(fileURLWithPath: stableID).standardizedFileURL.path == applicationURL.path else {
                return false
            }
            // A bundle path alone cannot distinguish an app from a replacement
            // installed at the same location. Bundled apps must use their bundle ID.
            return bundleIdentifier(at: applicationURL) == nil
        }

        guard let bundleIdentifier = bundleIdentifier(at: applicationURL) else {
            return false
        }
        return bundleIdentifier == stableID
    }

    static func canonicalReferenceID(for applicationURL: URL, fallbackID: String) -> String {
        bundleIdentifier(at: applicationURL.standardizedFileURL) ?? stableID(from: fallbackID)
    }

    private static func bundleIdentifier(at applicationURL: URL) -> String? {
        let infoPlistURL = applicationURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist")
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: infoPlistURL.path),
              let size = (attributes[.size] as? NSNumber)?.uint64Value,
              size <= maximumInfoPlistBytes,
              let data = try? Data(contentsOf: infoPlistURL, options: .mappedIfSafe),
              let info = try? PropertyListSerialization.propertyList(
                  from: data,
                  options: [],
                  format: nil
              ) as? [String: Any],
              let identifier = info["CFBundleIdentifier"] as? String else {
            return nil
        }
        let trimmedIdentifier = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedIdentifier.isEmpty ? nil : trimmedIdentifier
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
